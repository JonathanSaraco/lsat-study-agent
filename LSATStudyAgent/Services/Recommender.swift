import Foundation

/// What an advisor sees. Kept small and serialisable so an LLM advisor can receive it as JSON.
struct ProgressSnapshot: Codable, Equatable {
    var confidence: [String: Int]          // moduleID -> latest confidence 1...4
    var lastStudied: [String: Date]
    var upcomingModuleIDs: [String]        // in plan order
    var daysToTest: Int
}

struct StudyRecommendation: Equatable, Identifiable {
    var sectionID: String
    var moduleID: String
    var reason: String
    var alternatives: [String]
    var source: String

    var id: String { moduleID }
    var module: StudyModule? { Curriculum.shared.module(moduleID) }
}

/// Plug-in point for study decisions. `RuleBasedAdvisor` is free and on by default;
/// `LLMStudyAdvisor` asks a model and falls back to the rules if anything goes wrong.
protocol StudyAdvisor {
    var name: String { get }
    func recommendExtra(_ snapshot: ProgressSnapshot) async -> StudyRecommendation?
}

struct RuleBasedAdvisor: StudyAdvisor {
    var name: String { "Built-in rules" }
    func recommendExtra(_ snapshot: ProgressSnapshot) async -> StudyRecommendation? {
        Recommender.recommend(snapshot)
    }
}

enum Recommender {
    /// Weighted average confidence per scored section (LR, RC), counting only rated modules.
    static func sectionAverages(_ confidence: [String: Int], curriculum: Curriculum = .shared) -> [String: Double] {
        var sums: [String: (total: Double, weight: Double)] = [:]
        for (id, value) in confidence {
            guard let module = curriculum.module(id), let section = curriculum.section(module.sectionID),
                  section.examWeight > 0 else { continue }
            let w = Double(max(module.weight, 1))
            sums[section.id, default: (0, 0)].total += Double(value) * w
            sums[section.id, default: (0, 0)].weight += w
        }
        return sums.compactMapValues { $0.weight > 0 ? $0.total / $0.weight : nil }
    }

    /// Picks the section with the lowest confidence, then the weakest module in it.
    static func recommend(_ snapshot: ProgressSnapshot, curriculum: Curriculum = .shared) -> StudyRecommendation? {
        let learnable = Set(curriculum.learningModules.map(\.id))
        let rated = snapshot.confidence.filter { learnable.contains($0.key) }

        guard !rated.isEmpty else {
            // Nothing rated yet: get ahead on the next topic in the plan.
            let nextID = snapshot.upcomingModuleIDs.first { learnable.contains($0) }
                ?? curriculum.learningModules.first { $0.tier == .core }?.id
            guard let id = nextID, let module = curriculum.module(id) else { return nil }
            return StudyRecommendation(sectionID: module.sectionID, moduleID: id,
                                       reason: "You haven't rated any topics yet, so get a head start on your next one.",
                                       alternatives: [], source: "Built-in rules")
        }

        let averages = sectionAverages(rated, curriculum: curriculum)
        guard let weakest = averages.min(by: { a, b in
            a.value != b.value ? a.value < b.value
                : (curriculum.section(a.key)?.examWeight ?? 0) > (curriculum.section(b.key)?.examWeight ?? 0)
        }) else { return nil }

        let candidates = rated.keys
            .compactMap { curriculum.module($0) }
            .filter { $0.sectionID == weakest.key }
            .sorted { a, b in
                let ca = rated[a.id] ?? 4, cb = rated[b.id] ?? 4
                if ca != cb { return ca < cb }
                if a.weight != b.weight { return a.weight > b.weight }
                return (snapshot.lastStudied[a.id] ?? .distantPast) < (snapshot.lastStudied[b.id] ?? .distantPast)
            }
        guard let pick = candidates.first, let section = curriculum.section(weakest.key) else { return nil }

        let level = Confidence(rawValue: rated[pick.id] ?? 3)?.title.lowercased() ?? "unrated"
        if (rated[pick.id] ?? 0) >= Confidence.mastered.rawValue {
            let setID = weakest.key == "lr" ? "lr.timed-sets" : "rc.timed-sets"
            return StudyRecommendation(sectionID: weakest.key, moduleID: setID,
                                       reason: "Every \(section.name) topic you've rated is strong. A timed set keeps it sharp.",
                                       alternatives: [], source: "Built-in rules")
        }
        var reason = String(format: "%@ is your least confident section (%.1f of 4). You rated \"%@\" %@",
                            section.name, weakest.value, pick.title, level)
        reason += pick.frequency.map { ", and it shows up \($0.lowercased())." } ?? "."
        return StudyRecommendation(sectionID: weakest.key, moduleID: pick.id, reason: reason,
                                   alternatives: candidates.dropFirst().prefix(2).map(\.id), source: "Built-in rules")
    }
}
