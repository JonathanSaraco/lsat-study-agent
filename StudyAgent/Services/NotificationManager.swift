import Foundation
import SwiftData
import UserNotifications

/// The app's own proactive reminders, separate from any calendar alerts:
/// - morning preview on study days
/// - "up next" reminder before each session, with Studied / Skip actions
/// - a nudge after the session ends if it wasn't reported, and a last call the next morning
/// - a confidence check right after "Studied"
/// - a weekly briefing
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    enum ID {
        static let milestoneCategory = "MILESTONE"
        static let confidenceCategory = "CONFIDENCE"
        static let studied = "STUDIED"
        static let skip = "SKIP"
        static let ratePrefix = "RATE_"
    }

    private let budget = 60   // iOS keeps at most 64 pending local notifications

    /// Call once at launch so notification actions work even when the app was not running.
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let studied = UNNotificationAction(identifier: ID.studied, title: "Studied", options: [],
                                           icon: UNNotificationActionIcon(systemImageName: "checkmark.circle"))
        let skip = UNNotificationAction(identifier: ID.skip, title: "Skip (move to next session)", options: [.destructive],
                                        icon: UNNotificationActionIcon(systemImageName: "forward"))
        let milestone = UNNotificationCategory(identifier: ID.milestoneCategory, actions: [studied, skip],
                                               intentIdentifiers: [], options: [.customDismissAction])
        let rates = Confidence.allCases.map {
            UNNotificationAction(identifier: ID.ratePrefix + "\($0.rawValue)", title: $0.title, options: [],
                                 icon: UNNotificationActionIcon(systemImageName: $0.symbol))
        }
        let confidence = UNNotificationCategory(identifier: ID.confidenceCategory, actions: rates, intentIdentifiers: [])
        center.setNotificationCategories([milestone, confidence])
    }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: Scheduling

    @MainActor
    func reschedule(_ context: ModelContext, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard AppPrefs.remindersEnabled else { return }

        let calendar = Calendar.current
        let lead = Double(AppPrefs.leadMinutes) * 60
        let upcoming = PlanEngine.planned(context).filter { $0.endDate.addingTimeInterval(36 * 3600) > now }
        var requests: [UNNotificationRequest] = []

        // Check-in for sessions that already need a report.
        let overdue = PlanEngine.overdue(context, now: now)
        if !overdue.isEmpty, let nineAM = nextMorning(after: now) {
            requests.append(request("checkin", at: nineAM, content: checkInContent(overdue)))
        }
        if AppPrefs.weeklyBriefing, let sunday = nextWeekday(1, hour: 18, after: now),
           let content = briefingContent(context, weekStart: sunday) {
            requests.append(request("briefing", at: sunday, content: content))
        }

        for m in upcoming {
            guard requests.count < budget - 3 else { break }
            let key = m.id.uuidString
            // Morning preview when the session is later in the day.
            if calendar.component(.hour, from: m.date) >= 11,
               let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: m.date), morning > now {
                requests.append(request("m-\(key)-morning", at: morning,
                                        content: content(for: m, title: "Today: \(m.title)",
                                                         body: "\(m.date.formatted(date: .omitted, time: .shortened)) · \(m.durationMinutes) min. \(focusLine(m))")))
            }
            let remind = m.date.addingTimeInterval(-lead)
            if remind > now {
                requests.append(request("m-\(key)-remind", at: remind,
                                        content: content(for: m, title: "Up next: \(m.title)",
                                                         body: "Starts \(m.date.formatted(date: .omitted, time: .shortened)) · \(m.durationMinutes) min. \(focusLine(m))")))
            }
            guard AppPrefs.nudgesEnabled else { continue }
            let nudge = m.endDate.addingTimeInterval(30 * 60)
            if nudge > now {
                requests.append(request("m-\(key)-nudge", at: nudge,
                                        content: content(for: m, title: "Did you get to \(m.title)?",
                                                         body: "Tap Studied or Skip so I can keep your plan on track. Skipping moves it to your next session.")))
            }
            if let lastCall = nextMorning(after: m.endDate), lastCall > now {
                let days = daysToTest(from: lastCall)
                requests.append(request("m-\(key)-lastcall", at: lastCall,
                                        content: content(for: m, title: "\(m.title) is still open",
                                                         body: "Your plan is waiting on this one\(days.map { ", and test day is \($0) days away" } ?? ""). Report it and I'll adjust the rest.")))
            }
        }
        for r in requests.prefix(budget) { try? await center.add(r) }
    }

    /// Sends the next session's reminder in 5 seconds so you can try the actions.
    @MainActor
    func sendTest(_ context: ModelContext) async {
        _ = await requestAuthorization()
        guard let next = PlanEngine.next(context) else { return }
        let c = content(for: next, title: "Up next: \(next.title)", body: "This is a test. Studied and Skip really update your plan.")
        let r = UNNotificationRequest(identifier: "test-\(UUID().uuidString)", content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        try? await UNUserNotificationCenter.current().add(r)
    }

    @MainActor
    func updateBadge(_ context: ModelContext) async {
        let count = PlanEngine.overdue(context).count + PlanEngine.awaitingRating(context).count
        try? await UNUserNotificationCenter.current().setBadgeCount(AppPrefs.remindersEnabled ? count : 0)
    }

    // MARK: Content

    @MainActor
    private func content(for m: Milestone, title: String, body: String) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = title
        c.subtitle = Curriculum.shared.section(m.sectionID)?.name ?? m.kind.title
        c.body = body
        c.sound = .default
        c.categoryIdentifier = ID.milestoneCategory
        c.threadIdentifier = m.id.uuidString
        c.userInfo = ["milestoneID": m.id.uuidString]
        return c
    }

    @MainActor
    private func focusLine(_ m: Milestone) -> String {
        if let module = m.modules.first, m.kind != .fullTest, m.kind != .diagnostic { return module.summary }
        switch m.kind {
        case .fullTest, .diagnostic: return "Full timed PrepTest in LawHub. Clear the time and silence your phone."
        case .review where m.moduleIDs.isEmpty: return "I'll pick your weakest topic."
        default: return ""
        }
    }

    @MainActor
    private func checkInContent(_ overdue: [Milestone]) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = overdue.count == 1 ? "Check in: \(overdue[0].title)" : "\(overdue.count) sessions need a check-in"
        c.body = "Tell me what you studied and what you skipped so I can move your plan around it."
        c.sound = .default
        if overdue.count == 1 {
            c.categoryIdentifier = ID.milestoneCategory
            c.userInfo = ["milestoneID": overdue[0].id.uuidString]
        }
        return c
    }

    @MainActor
    private func briefingContent(_ context: ModelContext, weekStart: Date) -> UNMutableNotificationContent? {
        guard let weekEnd = Calendar.current.date(byAdding: .day, value: 7, to: weekStart) else { return nil }
        let week = PlanEngine.planned(context).filter { $0.date >= weekStart && $0.date < weekEnd }
        guard !week.isEmpty else { return nil }
        let c = UNMutableNotificationContent()
        c.title = "Your LSAT week: \(week.count) session\(week.count == 1 ? "" : "s")"
        var body = week.prefix(3).map(\.title).joined(separator: ", ")
        if week.count > 3 { body += " and more." }
        if let rec = Recommender.recommend(PlanEngine.snapshot(context)), let section = Curriculum.shared.section(rec.sectionID),
           !PlanEngine.progress(context).isEmpty {
            body += " Weakest area: \(section.shortName), \(rec.module?.title ?? "")."
        }
        c.body = body
        return c
    }

    private func request(_ id: String, at date: Date, content: UNNotificationContent) -> UNNotificationRequest {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return UNNotificationRequest(identifier: id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    private func nextMorning(after date: Date) -> Date? {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date)) else { return nil }
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
    }

    private func nextWeekday(_ weekday: Int, hour: Int, after date: Date) -> Date? {
        Calendar.current.nextDate(after: date, matching: DateComponents(hour: hour, minute: 0, weekday: weekday),
                                  matchingPolicy: .nextTime)
    }

    private func daysToTest(from date: Date) -> Int? {
        guard let test = PlanSettings.load()?.testDate else { return nil }
        return Calendar.current.dateComponents([.day], from: date, to: test).day
    }

    // MARK: Delegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let idString = info["milestoneID"] as? String, let id = UUID(uuidString: idString) else { return }
        let action = response.actionIdentifier
        await MainActor.run {
            let context = Persistence.container.mainContext
            guard let m = PlanEngine.milestones(context).first(where: { $0.id == id }) else { return }
            switch action {
            case ID.studied:
                PlanEngine.markStudied(m, context: context)
                Task { await self.askConfidence(for: m) }
            case ID.skip:
                PlanEngine.skip(m, reason: "Skipped from a notification", context: context)
            case let a where a.hasPrefix(ID.ratePrefix):
                if let value = Int(a.dropFirst(ID.ratePrefix.count)), let level = Confidence(rawValue: value) {
                    PlanEngine.rate(m, confidence: level, context: context)
                }
            default:
                AppRouter.shared.open(milestoneID: id)
            }
        }
    }

    @MainActor
    private func askConfidence(for m: Milestone) async {
        let c = UNMutableNotificationContent()
        c.title = "How confident do you feel?"
        c.body = "\(m.title): rate it so I know what to bring back for review."
        c.categoryIdentifier = ID.confidenceCategory
        c.userInfo = ["milestoneID": m.id.uuidString]
        let r = UNNotificationRequest(identifier: "rate-\(m.id.uuidString)", content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false))
        try? await UNUserNotificationCenter.current().add(r)
    }
}
