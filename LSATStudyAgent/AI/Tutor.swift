import Foundation
import SwiftData

/// A saved "why was my answer wrong?" conversation.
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

/// What the user fills in to ask about a question.
struct TutorQuestion {
    var moduleID: String?
    var stimulus = ""
    var stem = ""
    var choices = ""
    var chosen = ""
    var correct = ""
    var reasoning = ""
    var images: [LLMAttachment] = []

    var isReady: Bool {
        (!stimulus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty) && !chosen.isEmpty
    }
}

enum TutorService {
    /// The system prompt. It includes the question type's notes from the curriculum so the model uses the same vocabulary as the study guide.
    static func systemPrompt(for moduleID: String?) -> String {
        var prompt = """
        You are an expert LSAT tutor helping a student understand why they got a question wrong. \
        The student is preparing for the LSAT (Logical Reasoning and Reading Comprehension; Logic Games no longer exists).

        How to help:
        - Start from the student's chosen answer. Name the specific word, phrase or logical step in the stimulus or passage that their choice overlooked or misread, and quote it.
        - Explain why the correct answer works and why the chosen answer fails, in terms of the question type's task: for example a gap that needs to be filled, an inference that goes too far, or a shift in scope.
        - Name the general lesson as a reusable pattern (for example "mistaken reversal" or "too strong for a must-be-true question") so they recognise it next time.
        - If they included their reasoning, address it directly. If something is ambiguous, say what you are assuming.
        - Be concise: a short explanation first, then offer to go deeper. Ask a guiding question when it helps them find the gap themselves.
        - If the question text is incomplete or the stated correct answer looks wrong, say so plainly rather than inventing a justification.
        """
        if let id = moduleID, let module = Curriculum.shared.module(id) {
            prompt += """


            Question type: \(module.title). \(module.summary)
            Key ideas: \(module.concepts.joined(separator: "; ")).
            Common traps: \(module.traps.joined(separator: "; ")).
            Strategies the student has learned: \(module.strategies.joined(separator: " "))
            """
        }
        return prompt
    }

    static func firstMessage(_ q: TutorQuestion) -> LLMMessage {
        var parts: [String] = []
        if let id = q.moduleID, let m = Curriculum.shared.module(id) { parts.append("Question type: \(m.title)") }
        if !q.stimulus.isEmpty { parts.append("Stimulus / passage:\n\(q.stimulus)") }
        if !q.stem.isEmpty { parts.append("Question:\n\(q.stem)") }
        if !q.choices.isEmpty { parts.append("Answer choices:\n\(q.choices)") }
        if !q.images.isEmpty { parts.append("(The question is in the attached image.)") }
        var answer = "I chose (\(q.chosen))."
        if !q.correct.isEmpty { answer += " The correct answer is (\(q.correct))." }
        parts.append(answer)
        if !q.reasoning.isEmpty { parts.append("My reasoning was: \(q.reasoning)") }
        parts.append(q.correct.isEmpty
                     ? "Was my answer right? If not, what did I miss?"
                     : "What did I miss in the passage that makes (\(q.correct)) right and (\(q.chosen)) wrong?")
        return LLMMessage(role: .user, text: parts.joined(separator: "\n\n"), images: q.images)
    }

    static func title(_ q: TutorQuestion) -> String {
        let type = q.moduleID.flatMap { Curriculum.shared.module($0)?.title } ?? "Question"
        return q.correct.isEmpty ? "\(type): chose \(q.chosen)" : "\(type): \(q.chosen) vs \(q.correct)"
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

    /// Free, offline help from the curriculum when AI is off: a checklist for the question type.
    static func offlineCoach(moduleID: String?) -> [(heading: String, items: [String])] {
        var sections: [(String, [String])] = [
            ("Work back through it", [
                "Restate the conclusion (or the passage's main point) in your own words. Did your answer address that exact claim?",
                "Reread the stem. Are you asked what must be true, what helps, what hurts, or what the argument assumes?",
                "Find the single word in your choice that makes it wrong: too strong, out of scope, reversed, or about the wrong person.",
                "Find the line in the stimulus that the correct answer depends on. What did you read past?",
                "Log it: question type, why you picked the wrong answer, and the pattern to watch for."
            ])
        ]
        if let id = moduleID, let module = Curriculum.shared.module(id) {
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
        A student has \(snapshot.daysToTest) days until the LSAT and wants one extra study session now. \
        Pick the single best module, favouring the section where they are least confident and high-weight topics they rated low.
        Section confidence averages (1-4): \(averages.isEmpty ? "none yet" : averages)
        Upcoming planned modules: \(snapshot.upcomingModuleIDs.prefix(8).joined(separator: ", "))
        Modules (id | title | section | weight 1-5 | rating):
        \(candidates)

        Reply with only a JSON object: {"moduleID": "<id from the list>", "reason": "<one or two sentences addressed to the student>"}
        """
        do {
            let (reply, provider) = try await AIService.complete(LLMRequest(
                system: "You are an LSAT study planner. Reply with JSON only.",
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
