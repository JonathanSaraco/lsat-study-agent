import Foundation

/// How often the user wants to study. Each preset maps to a default set of weekdays the user can adjust.
enum StudyFrequency: String, Codable, CaseIterable, Identifiable {
    case daily, sixPerWeek, fivePerWeek, fourPerWeek, threePerWeek, twicePerWeek, custom

    var id: Self { self }

    var title: String {
        switch self {
        case .daily: "Every day"
        case .sixPerWeek: "6 days a week"
        case .fivePerWeek: "5 days a week"
        case .fourPerWeek: "4 days a week"
        case .threePerWeek: "3 days a week"
        case .twicePerWeek: "Twice a week"
        case .custom: "Custom days"
        }
    }

    /// Weekdays use Calendar numbering: 1 = Sunday ... 7 = Saturday.
    var defaultWeekdays: Set<Int> {
        switch self {
        case .daily: [1, 2, 3, 4, 5, 6, 7]
        case .sixPerWeek: [2, 3, 4, 5, 6, 7]
        case .fivePerWeek: [2, 3, 4, 5, 6]
        case .fourPerWeek: [2, 3, 5, 7]
        case .threePerWeek: [2, 4, 6]
        case .twicePerWeek: [3, 7]
        case .custom: [2, 4, 6]
        }
    }
}

/// The user's plan inputs. Stored as JSON in UserDefaults.
struct PlanSettings: Codable, Equatable {
    var goalDate: Date
    var startDate: Date
    var frequency: StudyFrequency
    var weekdays: Set<Int>
    var startMinutes: Int            // minutes after midnight
    var sessionMinutes: Int

    static var `default`: PlanSettings {
        let cal = Calendar.current
        let fallback = cal.date(byAdding: .day, value: 90, to: Date()) ?? Date()
        let upcoming = (Curriculum.shared.goal.dates ?? []).compactMap(\.value)
            .first { $0 > (cal.date(byAdding: .day, value: 45, to: Date()) ?? Date()) }
        return PlanSettings(goalDate: upcoming ?? fallback, startDate: cal.startOfDay(for: Date()),
                            frequency: .fivePerWeek, weekdays: StudyFrequency.fivePerWeek.defaultWeekdays,
                            startMinutes: 19 * 60, sessionMinutes: 60)
    }

    private static let key = "planSettings.v1"

    static func load(_ defaults: UserDefaults = AppPrefs.store) -> PlanSettings? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PlanSettings.self, from: data)
    }

    func save(_ defaults: UserDefaults = AppPrefs.store) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    static func clear(_ defaults: UserDefaults = AppPrefs.store) { defaults.removeObject(forKey: key) }
}

/// App-wide switches. Views bind to these keys with @AppStorage; services read them through `AppPrefs`.
enum PrefKey {
    static let remindersEnabled = "remindersEnabled"
    static let leadMinutes = "leadMinutes"
    static let nudgesEnabled = "nudgesEnabled"
    static let weeklyBriefing = "weeklyBriefing"
    static let calendarSync = "calendarSyncEnabled"
    static let calendarAlerts = "calendarAlerts"
    static let autoReview = "autoReviewShakyTopics"
}

enum AppPrefs {
    /// Swapped for a scratch suite in tests so they never touch the real app's settings.
    nonisolated(unsafe) static var store: UserDefaults = .standard
    private static var d: UserDefaults { store }
    private static func bool(_ key: String, default value: Bool) -> Bool {
        d.object(forKey: key) == nil ? value : d.bool(forKey: key)
    }

    static var remindersEnabled: Bool { bool(PrefKey.remindersEnabled, default: false) }
    static var leadMinutes: Int { d.object(forKey: PrefKey.leadMinutes) == nil ? 15 : d.integer(forKey: PrefKey.leadMinutes) }
    static var nudgesEnabled: Bool { bool(PrefKey.nudgesEnabled, default: true) }
    static var weeklyBriefing: Bool { bool(PrefKey.weeklyBriefing, default: true) }
    static var calendarSync: Bool { bool(PrefKey.calendarSync, default: false) }
    static var calendarAlerts: Bool { bool(PrefKey.calendarAlerts, default: false) }
    static var autoReview: Bool { bool(PrefKey.autoReview, default: true) }
}
