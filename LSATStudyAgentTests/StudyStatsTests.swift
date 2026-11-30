import Foundation
import Testing
@testable import LSATStudyAgent

struct StudyStatsTests {
    private let calendar = Calendar.current

    private func session(daysAgo: Int, from now: Date, status: SessionStatus) -> StudySession {
        let date = calendar.date(byAdding: .day, value: -daysAgo, to: now)!
        return StudySession(date: date, durationMinutes: 60, topic: .review, status: status)
    }

    @Test func streakCountsCompletedStudyDaysAndStopsAtASkip() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        let sessions = [
            session(daysAgo: 0, from: now, status: .planned),    // today, still pending
            session(daysAgo: 1, from: now, status: .completed),
            session(daysAgo: 2, from: now, status: .completed),
            session(daysAgo: 3, from: now, status: .skipped),
            session(daysAgo: 4, from: now, status: .completed)
        ]
        #expect(StudyStats.streak(sessions, now: now) == 2)
    }

    @Test func streakIsZeroWithNoHistory() {
        #expect(StudyStats.streak([], now: Date()) == 0)
    }
}
