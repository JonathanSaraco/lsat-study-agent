import Foundation

/// User settings. Views bind to these keys with @AppStorage; services read them with `load()`.
struct StudyPreferences: Equatable {
    var notificationsEnabled = false
    var startMinutes = 19 * 60          // minutes after midnight
    var sessionMinutes = 60
    var daysMask = 0b0111110            // bit (weekday - 1); Sunday = 1 ... Saturday = 7. Default Mon-Fri.
    var leadMinutes = 10                // notify this many minutes before a session

    enum Key {
        static let notificationsEnabled = "notificationsEnabled"
        static let startMinutes = "studyStartMinutes"
        static let sessionMinutes = "sessionMinutes"
        static let daysMask = "studyDaysMask"
        static let leadMinutes = "leadMinutes"
    }

    func studies(onWeekday weekday: Int) -> Bool {
        daysMask & (1 << (weekday - 1)) != 0
    }

    static func load(_ defaults: UserDefaults = .standard) -> StudyPreferences {
        var p = StudyPreferences()
        if defaults.object(forKey: Key.notificationsEnabled) != nil { p.notificationsEnabled = defaults.bool(forKey: Key.notificationsEnabled) }
        if defaults.object(forKey: Key.startMinutes) != nil { p.startMinutes = defaults.integer(forKey: Key.startMinutes) }
        if defaults.object(forKey: Key.sessionMinutes) != nil { p.sessionMinutes = defaults.integer(forKey: Key.sessionMinutes) }
        if defaults.object(forKey: Key.daysMask) != nil { p.daysMask = defaults.integer(forKey: Key.daysMask) }
        if defaults.object(forKey: Key.leadMinutes) != nil { p.leadMinutes = defaults.integer(forKey: Key.leadMinutes) }
        return p
    }
}
