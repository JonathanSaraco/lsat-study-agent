import AppIntents
import Foundation

/// Siri, Shortcuts, Spotlight and the Action button: check or report your next LSAT session without opening the app.
struct NextSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Next LSAT Session"
    static let description = IntentDescription("Tells you what your next LSAT study session is and when.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = Persistence.container.mainContext
        guard let next = PlanEngine.next(context) else { return .result(dialog: "You have no study sessions planned.") }
        let when = next.date.formatted(.relative(presentation: .named))
        return .result(dialog: "\(next.title), \(when), for \(next.durationMinutes) minutes.")
    }
}

struct MarkStudiedIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark LSAT Session Studied"
    static let description = IntentDescription("Marks your current or most recent LSAT session as studied.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = Persistence.container.mainContext
        let now = Date()
        guard let m = PlanEngine.planned(context).first(where: { $0.date <= now.addingTimeInterval(3600) }) else {
            return .result(dialog: "There's no session to mark yet.")
        }
        PlanEngine.markStudied(m, context: context)
        return .result(dialog: "Nice work. \(m.title) is done. Open the app to rate how confident you feel.")
    }
}

struct SkipSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Skip Next LSAT Session"
    static let description = IntentDescription("Skips your next session and shifts the rest of the plan by one session.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = Persistence.container.mainContext
        guard let m = PlanEngine.next(context) else { return .result(dialog: "You have no study sessions planned.") }
        PlanEngine.skip(m, reason: "Skipped with Siri", context: context)
        let moved = m.status == .planned ? " It's now \(m.date.formatted(.relative(presentation: .named)))." : ""
        return .result(dialog: "Skipped \(m.title).\(moved)")
    }
}

struct StudyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextSessionIntent(), phrases: ["What's my next \(.applicationName) session",
                                                           "Next session in \(.applicationName)"],
                    shortTitle: "Next session", systemImageName: "calendar")
        AppShortcut(intent: MarkStudiedIntent(), phrases: ["Mark my \(.applicationName) session studied",
                                                           "I studied in \(.applicationName)"],
                    shortTitle: "Studied", systemImageName: "checkmark.circle")
        AppShortcut(intent: SkipSessionIntent(), phrases: ["Skip my next \(.applicationName) session"],
                    shortTitle: "Skip", systemImageName: "forward")
    }
}
