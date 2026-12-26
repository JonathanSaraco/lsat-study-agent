import Foundation
import SwiftData

/// A saved "what did I miss?" conversation.
@Model
final class TutorThread {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var title: String
    var moduleID: String?
    /// Fixed for the life of the thread: Claude rejects a conversation whose system prompt changes.
    var systemPrompt: String
    var turnsData: Data

    init(title: String, moduleID: String?, systemPrompt: String, firstMessage: LLMMessage) {
        id = UUID()
        createdAt = Date()
        updatedAt = Date()
        self.title = title
        self.moduleID = moduleID
        self.systemPrompt = systemPrompt
        turnsData = (try? JSONEncoder().encode([firstMessage])) ?? Data()
    }

    var turns: [LLMMessage] {
        get { (try? JSONDecoder().decode([LLMMessage].self, from: turnsData)) ?? [] }
        set { turnsData = (try? JSONEncoder().encode(newValue)) ?? Data(); updatedAt = Date() }
    }

    var module: StudyModule? { moduleID.flatMap { Curriculum.shared.module($0) } }
}

/// What the user fills in to ask about something they got wrong or don't follow.
struct TutorQuestion {
    var moduleID: String?
    var material = ""        // passage, code, problem or notes
    var question = ""
    var choices = ""
    var answer = ""
    var correct = ""
    var reasoning = ""
    var images: [LLMAttachment] = []

    var isReady: Bool {
        let hasQuestion = !Self.isBlank(material) || !Self.isBlank(question) || !images.isEmpty
        return hasQuestion && !Self.isBlank(answer)
    }

    static func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

enum TutorService {
    /// The system prompt. It includes the topic's notes from the curriculum so the model uses the same vocabulary as the study guide.
    static func systemPrompt(for moduleID: String?, curriculum: Curriculum = .shared) -> String {
        var prompt = """
        You are an expert tutor helping a student understand what they got wrong. \
        They are studying \(curriculum.name) and working towards \(curriculum.goal.name).
        About the subject: \(curriculum.summary)

        How to help:
        - Start from the student's own answer. Name the specific step, assumption or detail that it overlooked or misread, and quote it when you can.
        - Explain why the correct answer works and why theirs falls short, in terms of what the question asks for.
        - Name the general lesson as a reusable pattern so they recognise it next time.
        - If they included their reasoning, address it directly. If something is ambiguous, say what you are assuming.
        - Be concise: a short explanation first, then offer to go deeper. Ask a guiding question when it helps them find the gap themselves.
        - If the question is incomplete or the stated correct answer looks wrong, say so plainly rather than inventing a justification.
        """
        if let id = moduleID, let module = curriculum.module(id) {
            prompt += """


            Topic: \(module.title). \(module.summary)
            Key ideas: \(module.concepts.joined(separator: "; ")).
            Common traps: \(module.traps.joined(separator: "; ")).
            Strategies the student has learned: \(module.strategies.joined(separator: " "))
            """
        }
        return prompt
    }

    static func firstMessage(_ q: TutorQuestion, curriculum: Curriculum = .shared) -> LLMMessage {
        var parts: [String] = []
        if let id = q.moduleID, let m = curriculum.module(id) { parts.append("Topic: \(m.title)") }
        if !q.material.isEmpty { parts.append("Material:\n\(q.material)") }
        if !q.question.isEmpty { parts.append("Question:\n\(q.question)") }
        if !q.choices.isEmpty { parts.append("Answer choices:\n\(q.choices)") }
        if !q.images.isEmpty { parts.append("(See the attached image.)") }
        parts.append("My answer:\n\(q.answer)")
        if !q.correct.isEmpty { parts.append("The correct answer:\n\(q.correct)") }
        if !q.reasoning.isEmpty { parts.append("My reasoning was: \(q.reasoning)") }
        parts.append(q.correct.isEmpty ? "Was my answer right? If not, what did I miss?"
                     : "What did I miss that makes the correct answer right and mine wrong?")
        return LLMMessage(role: .user, text: parts.joined(separator: "\n\n"), images: q.images)
    }

    static func title(_ q: TutorQuestion, curriculum: Curriculum = .shared) -> String {
        let topic = q.moduleID.flatMap { curriculum.module($0)?.title } ?? "Question"
        let detail = (TutorQuestion.isBlank(q.question) ? q.answer : q.question)
            .trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        return "\(topic): \(detail.count > 40 ? detail.prefix(40) + "…" : detail)"
    }

    /// Sends the thread to the active provider and appends the reply. History is append-only.
    @MainActor
    static func send(_ thread: TutorThread, context: ModelContext) async throws {
        let request = LLMRequest(system: thread.systemPrompt, messages: thread.turns)
        let (reply, provider) = try await AIService.complete(request)
        var turns = thread.turns
        turns.append(LLMMessage(role: .assistant, text: reply.text, providerPayload: reply.payload,
                                providerID: provider.id, model: reply.model))
        thread.turns = turns
        try? context.save()
    }

    @MainActor
    static func appendUser(_ text: String, to thread: TutorThread, context: ModelContext) {
        var turns = thread.turns
        turns.append(LLMMessage(role: .user, text: text))
        thread.turns = turns
        try? context.save()
    }

    /// Free, offline help from the curriculum when AI is off: a checklist for the topic.
    static func offlineCoach(moduleID: String?, curriculum: Curriculum = .shared) -> [(heading: String, items: [String])] {
        var sections: [(String, [String])] = [
            ("Work back through it", [
                "Restate what the question asks in your own words. Did your answer address exactly that?",
                "List what you were given and what you assumed. Which assumption wasn't justified?",
                "Find the first step where your answer and the correct one part ways.",
                "Explain the correct answer out loud without looking. Where do you get stuck?",
                "Log it: the topic, why you went wrong, and the pattern to watch for."
            ])
        ]
        if let id = moduleID, let module = curriculum.module(id) {
            sections.insert(("\(module.title): common traps", module.traps), at: 0)
            sections.insert(("\(module.title): what to check", module.strategies), at: 1)
        }
        return sections
    }
}

/// Uses the active model to pick an extra study topic. Falls back to the rules if the call fails or the answer is invalid.
struct LLMStudyAdvisor: StudyAdvisor {
    var name: String { (try? AIService.activeProvider().displayName) ?? "AI" }

    func recommendExtra(_ snapshot: ProgressSnapshot) async -> StudyRecommendation? {
        let fallback = Recommender.recommend(snapshot)
        let curriculum = Curriculum.shared
        let candidates = curriculum.learningModules.map { m -> String in
            let rating = snapshot.confidence[m.id].map { "rated \($0)/4" } ?? "not rated"
            return "\(m.id) | \(m.title) | section \(m.sectionID) | weight \(m.weight) | \(rating)"
        }.joined(separator: "\n")
        let averages = Recommender.sectionAverages(snapshot.confidence)
            .map { "\($0.key): \(String(format: "%.2f", $0.value))" }.joined(separator: ", ")
        let prompt = """
        A student of \(curriculum.name) has \(snapshot.daysToGoal) days until \(curriculum.goal.name) and wants one extra study session now. \
        Pick the single best module, favouring the section where they are least confident and high-weight topics they rated low.
        Section confidence averages (1-4): \(averages.isEmpty ? "none yet" : averages)
        Upcoming planned modules: \(snapshot.upcomingModuleIDs.prefix(8).joined(separator: ", "))
        Modules (id | title | section | weight 1-5 | rating):
        \(candidates)

        Reply with only a JSON object: {"moduleID": "<id from the list>", "reason": "<one or two sentences addressed to the student>"}
        """
        do {
            let (reply, provider) = try await AIService.complete(LLMRequest(
                system: "You are a study planner. Reply with JSON only.",
                messages: [LLMMessage(role: .user, text: prompt)], maxTokens: 4_000))
            guard let start = reply.text.firstIndex(of: "{"), let end = reply.text.lastIndex(of: "}"),
                  let data = String(reply.text[start...end]).data(using: .utf8),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = json["moduleID"] as? String, let module = curriculum.module(id) else { return fallback }
            return StudyRecommendation(sectionID: module.sectionID, moduleID: id,
                                       reason: json["reason"] as? String ?? fallback?.reason ?? "",
                                       alternatives: fallback?.alternatives ?? [], source: provider.displayName)
        } catch {
            return fallback
        }
    }
}
