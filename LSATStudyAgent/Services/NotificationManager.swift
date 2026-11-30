import Foundation
import SwiftData
import UserNotifications

/// Schedules local notifications for study sessions and handles the "Skip study" action.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    static let categoryID = "STUDY_SESSION"
    static let startActionID = "START_STUDY"
    static let skipActionID = "SKIP_STUDY"

    private let maxPending = 60   // iOS allows 64 pending local notifications

    /// Call once at launch so notification actions work even when the app was not running.
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let start = UNNotificationAction(identifier: NotificationManager.startActionID, title: "Start", options: [.foreground])
        let skip = UNTextInputNotificationAction(
            identifier: NotificationManager.skipActionID,
            title: "Skip study",
            options: [],
            textInputButtonTitle: "Skip",
            textInputPlaceholder: "Why are you skipping?"
        )
        let category = UNNotificationCategory(identifier: NotificationManager.categoryID, actions: [start, skip],
                                              intentIdentifiers: [], options: [])
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async -> Bool {
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        return granted ?? false
    }

    /// Clears pending notifications and re-creates them for upcoming planned sessions.
    @MainActor
    func rescheduleAll(context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        let prefs = StudyPreferences.load()
        guard prefs.notificationsEnabled else { return }

        let now = Date()
        let descriptor = FetchDescriptor<StudySession>(sortBy: [SortDescriptor(\.date)])
        let sessions = (try? context.fetch(descriptor)) ?? []
        let upcoming = sessions
            .filter { $0.status == .planned }
            .filter { fireDate(for: $0, prefs: prefs) > now }
            .prefix(maxPending)

        for session in upcoming {
            let fire = fireDate(for: session, prefs: prefs)
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(identifier: session.id.uuidString,
                                                content: makeContent(for: session), trigger: trigger)
            try? await center.add(request)
        }
    }

    /// Sends a notification for the next planned session in 5 seconds (handy for trying the Skip action).
    @MainActor
    func sendTest(context: ModelContext) async {
        _ = await requestAuthorization()
        let descriptor = FetchDescriptor<StudySession>(sortBy: [SortDescriptor(\.date)])
        let sessions = (try? context.fetch(descriptor)) ?? []
        guard let next = sessions.first(where: { $0.status == .planned && $0.date > Date() }) else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(identifier: "test-\(UUID().uuidString)",
                                            content: makeContent(for: next), trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    @MainActor
    private func fireDate(for session: StudySession, prefs: StudyPreferences) -> Date {
        session.date.addingTimeInterval(-Double(prefs.leadMinutes) * 60)
    }

    @MainActor
    private func makeContent(for session: StudySession) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Study time: \(session.topic.title)"
        let time = session.date.formatted(date: .omitted, time: .shortened)
        content.body = "\(time) · \(session.durationMinutes) min. Can't make it? Choose Skip study and tell me why."
        content.sound = .default
        content.categoryIdentifier = NotificationManager.categoryID
        content.userInfo = ["sessionID": session.id.uuidString]
        return content
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == NotificationManager.skipActionID,
              let idString = response.notification.request.content.userInfo["sessionID"] as? String,
              let id = UUID(uuidString: idString) else { return }

        let reason = (response as? UNTextInputNotificationResponse)?.userText ?? ""
        await MainActor.run {
            ScheduleEngine.skip(sessionID: id, reason: reason, context: Persistence.container.mainContext)
        }
    }
}
