import Foundation

enum StudyStats {
    /// Consecutive *study days* with a completed session, ending today.
    /// Days with no scheduled session (weekends, rest days) don't break the streak.
    /// A day that was skipped or never marked done does. Today doesn't count against you until it's over.
    static func streak(_ sessions: [StudySession], now: Date = Date(), calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: now)
        var byDay: [Date: [SessionStatus]] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            if day <= today { byDay[day, default: []].append(session.status) }
        }
        var streak = 0
        for day in byDay.keys.sorted(by: >) {
            let statuses = byDay[day] ?? []
            if statuses.contains(.completed) {
                streak += 1
            } else if day == today && !statuses.contains(.skipped) {
                continue
            } else {
                break
            }
        }
        return streak
    }
}
