import Foundation
import SwiftData

/// All plan changes go through here: create, studied, rate, skip, reviews, extra sessions.
/// Every change ends with `PlanCoordinator.changed`, which refreshes notifications, the calendar and the badge.
@MainActor
enum PlanEngine {
    // MARK: Queries

    static func milestones(_ context: ModelContext) -> [Milestone] {
        (try? context.fetch(FetchDescriptor<Milestone>(sortBy: [SortDescriptor(\.date)]))) ?? []
    }

    /// Planned, scheduled (non-extra) milestones in date order.
    static func planned(_ context: ModelContext) -> [Milestone] {
        milestones(context).filter { $0.status == .planned && !$0.isExtra }
    }

    static func next(_ context: ModelContext, now: Date = Date()) -> Milestone? {
        planned(context).first { $0.endDate >= now }
    }

    static func overdue(_ context: ModelContext, now: Date = Date()) -> [Milestone] {
        planned(context).filter { $0.needsCheckIn(now: now) }
    }

    static func awaitingRating(_ context: ModelContext) -> [Milestone] {
        milestones(context).filter { $0.status == .completed && $0.confidence == nil }
    }

    static func progress(_ context: ModelContext) -> [ModuleProgress] {
        (try? context.fetch(FetchDescriptor<ModuleProgress>())) ?? []
    }

    static func snapshot(_ context: ModelContext, now: Date = Date()) -> ProgressSnapshot {
        let progress = progress(context)
        let goalDate = PlanSettings.load()?.goalDate ?? now
        return ProgressSnapshot(
            confidence: Dictionary(progress.map { ($0.moduleID, $0.confidence) }, uniquingKeysWith: { a, _ in a }),
            lastStudied: Dictionary(progress.map { ($0.moduleID, $0.lastStudied) }, uniquingKeysWith: { a, _ in a }),
            upcomingModuleIDs: planned(context).filter { $0.date > now }.flatMap(\.moduleIDs),
            daysToGoal: max(0, Calendar.current.dateComponents([.day], from: now, to: goalDate).day ?? 0)
        )
    }

    // MARK: Creating the plan

    /// Replaces every upcoming planned milestone with a fresh plan. History (completed sessions, ratings, skips) is kept,
    /// and modules already rated Solid or better are not scheduled again.
    @discardableResult
    static func createPlan(_ settings: PlanSettings, context: ModelContext, now: Date = Date()) -> PlanPreview {
        for m in milestones(context) where m.status != .completed && !(m.isExtra) {
            context.delete(m)
        }
        let covered = Set(progress(context).filter { $0.confidence >= Confidence.solid.rawValue }.map(\.moduleID))
        let preview = PlanGenerator.preview(for: settings, covered: covered, now: now)
        for (item, slot) in zip(preview.items, preview.slots) {
            context.insert(Milestone(date: slot, durationMinutes: item.minutes, kind: item.kind,
                                     moduleIDs: item.moduleIDs, title: item.title, priority: item.priority))
        }
        settings.save()
        try? context.save()
        resolveAdaptiveReviews(context, now: now)
        PlanCoordinator.changed(context)
        return preview
    }

    // MARK: Reporting

    static func markStudied(_ milestone: Milestone, context: ModelContext, at date: Date = Date()) {
        guard milestone.status == .planned else { return }
        if milestone.kind == .review && milestone.moduleIDs.isEmpty { resolve(milestone, context: context) }
        milestone.status = .completed
        milestone.completedAt = date
        try? context.save()
        PlanCoordinator.changed(context)
    }

    /// Undoes `markStudied`: the session goes back on the plan at its original time and its rating is taken back.
    /// A session in the past then asks for a check-in again, where it can be skipped to the next slot.
    static func markNotStudied(_ milestone: Milestone, context: ModelContext) {
        guard milestone.status == .completed, !milestone.isExtra else { return }
        if let rating = milestone.confidence {
            let others = milestones(context).filter { $0.id != milestone.id && $0.status == .completed && $0.confidence != nil }
            for p in progress(context) where milestone.moduleIDs.contains(p.moduleID) {
                if let i = p.history.lastIndex(of: rating) { p.history.remove(at: i) }
                guard let latest = p.history.last else { context.delete(p); continue }
                p.confidence = latest
                p.timesStudied = max(1, p.timesStudied - 1)
                if let date = others.filter({ $0.moduleIDs.contains(p.moduleID) }).compactMap(\.completedAt).max() {
                    p.lastStudied = date
                }
            }
        }
        milestone.status = .planned
        milestone.completedAt = nil
        milestone.confidence = nil
        try? context.save()
        PlanCoordinator.changed(context)
    }

    /// Records how confident the user feels. Shaky or lost topics get a spaced review a few sessions later.
    static func rate(_ milestone: Milestone, confidence: Confidence, context: ModelContext, now: Date = Date()) {
        milestone.confidence = confidence.rawValue
        let rateable = milestone.moduleIDs.filter { Curriculum.shared.module($0).map { $0.tier != .activity } ?? false }
        let existing = Dictionary(progress(context).map { ($0.moduleID, $0) }, uniquingKeysWith: { a, _ in a })
        for id in rateable {
            if let p = existing[id] {
                p.confidence = confidence.rawValue
                p.history.append(confidence.rawValue)
                p.lastStudied = now
                p.timesStudied += 1
            } else {
                context.insert(ModuleProgress(moduleID: id, confidence: confidence.rawValue, date: now))
            }
        }
        try? context.save()
        if AppPrefs.autoReview, confidence.rawValue <= Confidence.shaky.rawValue,
           [.learn, .review, .practiceSet].contains(milestone.kind) {
            for id in rateable.prefix(2) { insertReview(moduleID: id, context: context, now: now) }
        }
        PlanCoordinator.changed(context)
    }

    /// Logs an extra, unscheduled session (from "Study something extra") and its rating in one go.
    static func logExtra(moduleID: String, confidence: Confidence, minutes: Int, context: ModelContext, now: Date = Date()) {
        guard let module = Curriculum.shared.module(moduleID) else { return }
        let m = Milestone(date: now.addingTimeInterval(-Double(minutes) * 60), durationMinutes: minutes,
                          kind: module.isRepeatable ? .practiceSet : .learn, moduleIDs: [moduleID],
                          title: module.title, priority: PlanGenerator.Priority.filler, isExtra: true)
        m.status = .completed
        m.completedAt = now
        context.insert(m)
        rate(m, confidence: confidence, context: context, now: now)
    }

    // MARK: Skipping

    /// Skips a milestone: it moves to the next study slot and everything after it shifts one slot later.
    /// If that pushes past the goal date, the lowest-priority optional sessions are trimmed.
    static func skip(_ milestone: Milestone, reason: String = "", context: ModelContext, now: Date = Date()) {
        guard milestone.status == .planned, !milestone.isExtra, let settings = PlanSettings.load() else { return }
        let scheduledFor = milestone.date
        let future = planned(context).filter { $0.id != milestone.id && $0.date >= milestone.date }
        let chain = [milestone] + future
        let slots = freeSlots(settings, context: context, now: now, after: max(milestone.date, now))
        apply(PlanGenerator.reflow(chain.map(entry), slotCount: slots.count), to: chain, slots: slots)

        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        milestone.skipCount += 1
        context.insert(SkipRecord(milestone: milestone, scheduledFor: scheduledFor,
                                  reason: trimmed.isEmpty ? "No reason given" : trimmed,
                                  movedTo: milestone.status == .planned ? milestone.date : nil))
        try? context.save()
        PlanCoordinator.changed(context)
    }

    /// Adds a spaced review of `moduleID` about four sessions out, shifting later sessions to make room.
    static func insertReview(moduleID: String, context: ModelContext, now: Date = Date(), offset: Int = 4) {
        guard let settings = PlanSettings.load(), let module = Curriculum.shared.module(moduleID) else { return }
        let future = planned(context).filter { $0.date > now }
        if future.contains(where: { $0.kind == .review && $0.moduleIDs == [moduleID] }) { return }
        let review = Milestone(date: now, durationMinutes: settings.sessionMinutes, kind: .review, moduleIDs: [moduleID],
                               title: "Review: \(module.title)", priority: PlanGenerator.Priority.extended)
        context.insert(review)
        // Keep the review ahead of the final checkpoint and wrap-up.
        let tail = future.lastIndex { $0.kind == .checkpoint || $0.kind == .wrapUp } ?? future.count
        var chain = future
        chain.insert(review, at: max(0, min(offset, tail, chain.count)))
        let slots = freeSlots(settings, context: context, now: now).filter { $0 >= (future.first?.date ?? now) }
        apply(PlanGenerator.reflow(chain.map(entry), slotCount: slots.count), to: chain, slots: slots)
        try? context.save()
    }

    /// Assigns a topic to adaptive "targeted review" sessions in the next two days, using the active advisor's rules.
    static func resolveAdaptiveReviews(_ context: ModelContext, now: Date = Date()) {
        let horizon = now.addingTimeInterval(2 * 86_400)
        for m in planned(context) where m.kind == .review && m.moduleIDs.isEmpty && m.date < horizon {
            resolve(m, context: context)
        }
        try? context.save()
    }

    // MARK: Helpers

    /// Study slots that aren't on a day where a scheduled session was already completed (for example, done early).
    private static func freeSlots(_ settings: PlanSettings, context: ModelContext, now: Date, after: Date? = nil) -> [Date] {
        let cal = Calendar.current
        let usedDays = Set(milestones(context).filter { $0.status == .completed && !$0.isExtra }.map { cal.startOfDay(for: $0.date) })
        return PlanGenerator.slots(for: settings, now: now, after: after).filter { !usedDays.contains(cal.startOfDay(for: $0)) }
    }

    private static func resolve(_ milestone: Milestone, context: ModelContext) {
        guard let rec = Recommender.recommend(snapshot(context)), let module = rec.module else { return }
        milestone.moduleIDs = [rec.moduleID]
        milestone.title = "Targeted review: \(module.title)"
    }

    private static func entry(_ m: Milestone) -> PlanGenerator.ReflowEntry {
        .init(id: m.id, priority: m.priority, kind: m.kind, moduleIDs: m.moduleIDs)
    }

    private static func apply(_ result: PlanGenerator.ReflowResult, to chain: [Milestone], slots: [Date]) {
        let byID = Dictionary(chain.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (entry, slot) in zip(result.kept, slots) {
            guard let m = byID[entry.id] else { continue }
            m.date = slot
            if let ids = result.merged[entry.id] {
                m.moduleIDs = ids
                m.title = PlanGenerator.learnItem(ids.compactMap { Curriculum.shared.module($0) },
                                                  minutes: m.durationMinutes).title
            }
        }
        for id in result.dropped { byID[id]?.status = .dropped }
        // Anything that still doesn't fit before the goal date is dropped too.
        for entry in result.kept.dropFirst(slots.count) { byID[entry.id]?.status = .dropped }
    }
}
