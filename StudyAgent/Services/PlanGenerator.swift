import Foundation

/// One planned session before it becomes a `Milestone`.
struct PlanItem: Equatable {
    var kind: MilestoneKind
    var moduleIDs: [String]
    var title: String
    var minutes: Int
    var priority: Int
}

/// How deep the plan can go with the sessions available.
enum PlanDepth: String, CaseIterable {
    case condensed, core, standard, comprehensive, mastery

    var title: String {
        switch self {
        case .condensed: "Condensed"
        case .core: "Core"
        case .standard: "Standard"
        case .comprehensive: "Comprehensive"
        case .mastery: "Mastery"
        }
    }

    var detail: String {
        switch self {
        case .condensed: "Not enough sessions for one topic each. Core topics are combined, so sessions move fast. Add study days or move your goal date for more depth."
        case .core: "Every core topic gets its own session, plus checkpoints. Extended topics are left out."
        case .standard: "All core topics plus some extended topics, with checkpoints and reviews of them."
        case .comprehensive: "Every core and extended topic, with a full checkpoint phase."
        case .mastery: "Every topic including deep dives, plus extra practice and targeted reviews of your weakest areas."
        }
    }
}

struct PlanPreview {
    var slots: [Date]
    var items: [PlanItem]
    var depth: PlanDepth
    var coveredModules: Int
    var totalModules: Int

    var checkpoints: Int { items.filter { $0.kind == .checkpoint || $0.kind == .baseline }.count }
    var totalHours: Double { Double(items.map(\.minutes).reduce(0, +)) / 60 }
    var sessionCount: Int { items.count }
}

/// Pure planning logic: slot generation, plan building and reflow after a skip. No SwiftData, so it's unit tested directly.
enum PlanGenerator {
    enum Priority {
        static let filler = 0, deep = 1, extended = 2, checkpointReview = 3, baseline = 3
        static let checkpoint = 4, lastCheckpoint = 5, projectCore = 5, core = 6, wrapUp = 7
    }

    // MARK: Slots

    /// Study slots from the start date (or the day after `after`) up to the day before the goal.
    static func slots(for settings: PlanSettings, now: Date = Date(), after: Date? = nil,
                      calendar: Calendar = .current) -> [Date] {
        let goalDay = calendar.startOfDay(for: settings.goalDate)
        var day = calendar.startOfDay(for: max(settings.startDate, now))
        if let after {
            let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: after)) ?? after
            day = max(day, next)
        }
        var result: [Date] = []
        while day < goalDay {
            if settings.weekdays.contains(calendar.component(.weekday, from: day)),
               let slot = calendar.date(bySettingHour: settings.startMinutes / 60, minute: settings.startMinutes % 60,
                                        second: 0, of: day),
               slot > now {
                result.append(slot)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    // MARK: Building a plan

    static func preview(for settings: PlanSettings, curriculum: Curriculum = .shared, covered: Set<String> = [],
                        now: Date = Date()) -> PlanPreview {
        let slots = slots(for: settings, now: now)
        var preview = build(sessionCount: slots.count, sessionMinutes: settings.sessionMinutes,
                            curriculum: curriculum, covered: covered)
        preview.slots = slots
        return preview
    }

    /// Builds exactly `n` items: baseline, learning (core, then extended, then deep), checkpoint cycles,
    /// projects, and a final wrap-up. More sessions means more depth. A phase is left out when the curriculum
    /// has no module with that role.
    static func build(sessionCount n: Int, sessionMinutes: Int, curriculum: Curriculum = .shared,
                      covered: Set<String> = []) -> PlanPreview {
        let learnable = curriculum.learningModules.filter { !covered.contains($0.id) }
        let core = interleave(learnable.filter { $0.tier == .core }, curriculum)
        let extended = interleave(learnable.filter { $0.tier == .extended }, curriculum)
        let deep = interleave(learnable.filter { $0.tier == .deep }, curriculum)
        let total = curriculum.learningModules.count
        guard n > 0 else { return PlanPreview(slots: [], items: [], depth: .condensed, coveredModules: 0, totalModules: total) }

        let checkpointModule = curriculum.module(role: .checkpoint)
        let reviewModule = curriculum.module(role: .checkpointReview)
        let sessionsPerCycle = checkpointModule == nil ? 0 : reviewModule == nil ? 1 : 2
        let allProjects = curriculum.modules(role: .project)
        let coreProjects = allProjects.filter { $0.tier == .core }

        // Reserve the structural sessions, then give the rest to learning.
        var wrapUp = n >= 4 ? 1 : 0
        var baseline = n >= 15 && checkpointModule != nil ? 1 : 0
        var projects: [[StudyModule]] = n >= 25 ? allProjects.map { [$0] }
            : n >= 8 ? coreProjects.map { [$0] }
            : n >= 3 && !coreProjects.isEmpty ? [coreProjects] : []
        var cycles = n >= 6 && checkpointModule != nil ? min(16, max(1, Int((Double(n) * 0.1).rounded()))) : 0
        func learnCount() -> Int { n - wrapUp - baseline - projects.count - sessionsPerCycle * cycles }
        let learnTarget = min(core.count, max(1, n / 3))
        while learnCount() < learnTarget {
            if cycles > 1 { cycles -= 1 }
            else if projects.count > 1 { projects = coreProjects.isEmpty ? [] : [coreProjects] }
            else if baseline == 1 { baseline = 0 }
            else if cycles == 1 { cycles = 0 }
            else if !projects.isEmpty { projects = [] }
            else if wrapUp == 1 { wrapUp = 0 }
            else { break }
        }

        // Learning sessions.
        let slotsForLearning = max(0, learnCount())
        var learn: [PlanItem] = []
        var depth: PlanDepth
        var coveredCount: Int
        if slotsForLearning < core.count {
            learn = pack(core, into: slotsForLearning, minutes: sessionMinutes, curriculum: curriculum)
            depth = .condensed
            coveredCount = slotsForLearning == 0 ? 0 : core.count
        } else {
            learn = core.map { learnItem([$0], minutes: sessionMinutes) }
            var remaining = slotsForLearning - core.count
            let ext = extended.prefix(remaining)
            learn += ext.map { learnItem([$0], minutes: sessionMinutes) }
            remaining -= ext.count
            let dp = deep.prefix(remaining)
            learn += dp.map { learnItem([$0], minutes: sessionMinutes) }
            remaining -= dp.count
            learn += filler(count: remaining, minutes: sessionMinutes, curriculum: curriculum)
            coveredCount = core.count + ext.count + dp.count
            if ext.isEmpty && !extended.isEmpty { depth = .core }
            else if ext.count < extended.count { depth = .standard }
            else if dp.count < deep.count || deep.isEmpty && remaining == 0 { depth = .comprehensive }
            else { depth = .mastery }
        }
        coveredCount += covered.intersection(Set(curriculum.learningModules.map(\.id))).count

        // Late-phase units: checkpoint cycles and projects.
        var cycleUnits: [[PlanItem]] = (0..<cycles).map { i in
            guard let checkpointModule else { return [] }
            var unit = [PlanItem(kind: .checkpoint, moduleIDs: [checkpointModule.id], title: "\(checkpointModule.title) \(i + 1)",
                                 minutes: max(sessionMinutes, checkpointModule.minutes),
                                 priority: i == cycles - 1 ? Priority.lastCheckpoint : Priority.checkpoint)]
            if let reviewModule {
                unit.append(PlanItem(kind: .checkpointReview, moduleIDs: [reviewModule.id], title: "\(reviewModule.title) \(i + 1)",
                                     minutes: max(sessionMinutes, reviewModule.minutes), priority: Priority.checkpointReview))
            }
            return unit
        }
        let projectUnits: [[PlanItem]] = projects.map { modules in
            let title = modules.count > 1 ? "\(modules[0].title) + \(modules.count - 1) more" : modules[0].title
            return [PlanItem(kind: .project, moduleIDs: modules.map(\.id), title: title,
                             minutes: max(sessionMinutes, modules.map(\.minutes).max() ?? 0),
                             priority: modules.contains { $0.tier == .core } ? Priority.projectCore : Priority.extended)]
        }
        var units: [[PlanItem]] = []
        if let last = cycleUnits.popLast() {
            units = cycleUnits + projectUnits + [last]
        } else {
            units = projectUnits
        }

        // Assemble: baseline, core-first learning, then the rest of learning spread between late units, then wrap-up.
        var items: [PlanItem] = []
        if baseline == 1, let checkpointModule {
            items.append(PlanItem(kind: .baseline, moduleIDs: [checkpointModule.id], title: "Baseline: \(checkpointModule.title)",
                                  minutes: max(sessionMinutes, checkpointModule.minutes), priority: Priority.baseline))
        }
        let coreSessions = depth == .condensed ? learn.count : core.count
        let lead = min(learn.count, max(coreSessions, n / 2 - baseline))
        items += learn.prefix(lead)
        let rest = Array(learn.dropFirst(lead))
        if units.isEmpty {
            items += rest
        } else {
            var cursor = 0
            for (i, unit) in units.enumerated() {
                let share = rest.count / units.count + (i < rest.count % units.count ? 1 : 0)
                items += rest[cursor..<(cursor + share)]
                cursor += share
                items += unit
            }
        }
        if wrapUp == 1 {
            items.append(PlanItem(kind: .wrapUp, moduleIDs: curriculum.modules(role: .wrapUp).map(\.id),
                                  title: "Final review and preparation", minutes: min(sessionMinutes, 45),
                                  priority: Priority.wrapUp))
        }
        return PlanPreview(slots: [], items: items, depth: depth,
                           coveredModules: min(coveredCount, total), totalModules: total)
    }

    // MARK: Building blocks

    static func learnItem(_ modules: [StudyModule], minutes: Int) -> PlanItem {
        let title = modules.count == 1 ? modules[0].title : "\(modules[0].title) + \(modules.count - 1) more"
        let priority: Int
        switch modules.map(\.tier).min() ?? .core {
        case .core: priority = Priority.core
        case .extended: priority = Priority.extended
        default: priority = Priority.deep
        }
        return PlanItem(kind: .learn, moduleIDs: modules.map(\.id), title: title, minutes: minutes, priority: priority)
    }

    /// Repeating work once every module is scheduled: practice drills shared out by section weight, plus adaptive reviews
    /// whose topic is picked from the user's weakest area when the session comes up.
    static func filler(count: Int, minutes: Int, curriculum: Curriculum) -> [PlanItem] {
        let drills = curriculum.sections.filter { $0.weight > 0 }
            .compactMap { s in curriculum.practiceModule(in: s.id).map { (module: $0, weight: s.weight) } }
        var picked = Array(repeating: 0, count: drills.count)
        return (0..<max(0, count)).map { i in
            // Two of every five sessions are adaptive reviews; all of them are if there are no drills.
            let next = drills.indices.min { Double(picked[$0]) / drills[$0].weight < Double(picked[$1]) / drills[$1].weight }
            guard let next, i % 5 != 1, i % 5 != 4 else {
                return PlanItem(kind: .review, moduleIDs: [], title: "Targeted review: weakest topic",
                                minutes: minutes, priority: Priority.filler)
            }
            picked[next] += 1
            let module = drills[next].module
            return PlanItem(kind: .practiceSet, moduleIDs: [module.id], title: module.title,
                            minutes: minutes, priority: Priority.filler)
        }
    }

    /// Orders modules so sections alternate in proportion to their weight, so a 0.6 section gets about twice
    /// the sessions of a 0.3 one.
    /// Within a section, curriculum order is kept, so prerequisites come first.
    static func interleave(_ modules: [StudyModule], _ curriculum: Curriculum) -> [StudyModule] {
        var queues: [String: [StudyModule]] = [:]
        var order: [String] = []
        for m in modules {
            if queues[m.sectionID] == nil { order.append(m.sectionID) }
            queues[m.sectionID, default: []].append(m)
        }
        let weight = { (id: String) in curriculum.section(id)?.weight ?? 0 }
        let weighted = order.filter { weight($0) > 0 }
        var picked: [String: Int] = [:]
        var result: [StudyModule] = []
        while weighted.contains(where: { !(queues[$0] ?? []).isEmpty }) {
            let next = weighted.filter { !(queues[$0] ?? []).isEmpty }
                .min { Double(picked[$0, default: 0]) / weight($0) < Double(picked[$1, default: 0]) / weight($1) }!
            result.append(queues[next]!.removeFirst())
            picked[next, default: 0] += 1
        }
        for id in order where weight(id) == 0 { result += queues[id] ?? [] }
        return result
    }

    /// Packs `modules` into `sessions` items. Each item keeps to one section and sections get sessions in proportion to their size.
    static func pack(_ modules: [StudyModule], into sessions: Int, minutes: Int, curriculum: Curriculum) -> [PlanItem] {
        guard sessions > 0, !modules.isEmpty else { return [] }
        var bySection: [String: [StudyModule]] = [:]
        var order: [String] = []
        for m in modules {
            if bySection[m.sectionID] == nil { order.append(m.sectionID) }
            bySection[m.sectionID, default: []].append(m)
        }
        // Allocate sessions to sections: at least one each while possible, rest by largest remainder.
        var alloc: [String: Int] = [:]
        if sessions < order.count {
            let ranked = order.sorted { (curriculum.section($0)?.weight ?? 0) > (curriculum.section($1)?.weight ?? 0) }
            for id in ranked.prefix(sessions) { alloc[id] = 1 }
            // Sections without a session are folded into the last allocated one.
            let leftovers = ranked.dropFirst(sessions).flatMap { bySection[$0] ?? [] }
            if let host = ranked.prefix(sessions).last { bySection[host, default: []] += leftovers }
            order = Array(ranked.prefix(sessions))
        } else {
            let totalCount = Double(modules.count)
            var remaining = sessions
            for id in order {
                let share = max(1, Int(Double(sessions) * Double(bySection[id]!.count) / totalCount))
                alloc[id] = min(share, bySection[id]!.count)
                remaining -= alloc[id]!
            }
            while remaining > 0 {
                guard let id = order.filter({ alloc[$0]! < bySection[$0]!.count })
                    .max(by: { Double(bySection[$0]!.count) / Double(alloc[$0]!) < Double(bySection[$1]!.count) / Double(alloc[$1]!) })
                else { break }
                alloc[id]! += 1
                remaining -= 1
            }
        }
        var perSection: [String: [PlanItem]] = [:]
        for id in order {
            let mods = bySection[id] ?? []
            let k = max(1, alloc[id] ?? 1)
            perSection[id] = (0..<k).compactMap { i in
                let lo = i * mods.count / k, hi = (i + 1) * mods.count / k
                return lo < hi ? learnItem(Array(mods[lo..<hi]), minutes: minutes) : nil
            }
        }
        // Interleave the section groups by weight.
        var result: [PlanItem] = []
        var picked: [String: Int] = [:]
        let weight = { (id: String) in max(curriculum.section(id)?.weight ?? 0, 0.01) }
        while order.contains(where: { !(perSection[$0] ?? []).isEmpty }) {
            let next = order.filter { !(perSection[$0] ?? []).isEmpty }
                .min { Double(picked[$0, default: 0]) / weight($0) < Double(picked[$1, default: 0]) / weight($1) }!
            result.append(perSection[next]!.removeFirst())
            picked[next, default: 0] += 1
        }
        return result
    }

    // MARK: Reflow after a skip

    struct ReflowEntry: Equatable {
        var id: UUID
        var priority: Int
        var kind: MilestoneKind
        var moduleIDs: [String]
    }

    struct ReflowResult: Equatable {
        var kept: [ReflowEntry]
        var dropped: [UUID]
        /// Entries whose modules were merged into an earlier entry, keyed by the surviving entry's id.
        var merged: [UUID: [String]]
    }

    /// Fits `entries` (in order) into `slotCount` slots. When there are too many, it drops the lowest-priority
    /// optional sessions first (latest first), then combines adjacent core learning sessions. The wrap-up is never dropped.
    static func reflow(_ entries: [ReflowEntry], slotCount: Int) -> ReflowResult {
        var list = entries
        var dropped: [UUID] = []
        var merged: [UUID: [String]] = [:]
        while list.count > max(slotCount, 0) {
            let droppable = list.indices.filter { list[$0].priority < Priority.core }
            if let idx = droppable.min(by: { list[$0].priority != list[$1].priority
                ? list[$0].priority < list[$1].priority : $0 > $1 }) {
                dropped.append(list.remove(at: idx).id)
                continue
            }
            let learnIdx = list.indices.filter { list[$0].kind == .learn }
            guard let last = learnIdx.last, let prev = learnIdx.dropLast().last else { break }
            list[prev].moduleIDs += list[last].moduleIDs
            merged[list[prev].id] = list[prev].moduleIDs
            merged[list[last].id] = nil
            dropped.append(list.remove(at: last).id)
        }
        return ReflowResult(kept: list, dropped: dropped, merged: merged)
    }
}
