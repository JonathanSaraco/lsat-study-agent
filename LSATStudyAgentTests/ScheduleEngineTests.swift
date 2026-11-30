import Foundation
import SwiftData
import Testing
@testable import LSATStudyAgent

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

private func sortedRaw(_ topics: [StudyTopic]) -> [String] {
    topics.map { $0.rawValue }.sorted()
}

struct ScheduleEngineTests {
    @Test func shuffleKeepsEveryTopic() {
        let input = StudyTopic.weeklyMix + StudyTopic.weeklyMix
        var generator = SeededGenerator(seed: 1)
        let output = ScheduleEngine.shuffledTopics(input, using: &generator)
        #expect(sortedRaw(output) == sortedRaw(input))
    }

    @Test(arguments: [1, 2, 3, 4, 5, 6, 7, 8] as [UInt64])
    func shuffleAvoidsBackToBackRepeats(seed: UInt64) {
        let input = Array((0..<4).map { _ in StudyTopic.weeklyMix }.joined())
        var generator = SeededGenerator(seed: seed)
        let output = ScheduleEngine.shuffledTopics(input, using: &generator)
        for i in 1..<output.count {
            #expect(output[i] != output[i - 1])
        }
    }

    @Test func studyDatesSkipUnselectedWeekdays() {
        let monday = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 6))!
        let prefs = StudyPreferences()   // Mon-Fri at 19:00
        let dates = ScheduleEngine.studyDates(from: monday, days: 14, prefs: prefs, now: monday)
        #expect(dates.count == 10)
        for date in dates {
            let weekday = Calendar.current.component(.weekday, from: date)
            #expect(weekday != 1 && weekday != 7)
        }
    }

    @Test func nextStudyDateAfterFridayIsMonday() {
        let friday = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 19))!
        let next = ScheduleEngine.nextStudyDate(after: friday, prefs: StudyPreferences())
        #expect(Calendar.current.component(.weekday, from: next) == 2)
    }

    @Test @MainActor func skipRecordsReasonAndKeepsTopicInRotation() throws {
        let container = try ModelContainer(
            for: StudySession.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let base = Date().addingTimeInterval(86_400)
        let topics: [StudyTopic] = [.logicalReasoning, .readingComprehension, .review]
        let created = topics.enumerated().map { index, topic in
            StudySession(date: base.addingTimeInterval(Double(index) * 86_400), durationMinutes: 60, topic: topic)
        }
        for session in created { context.insert(session) }

        ScheduleEngine.skip(sessionID: created[0].id, reason: "Too tired", context: context, reschedule: false)

        let all = try context.fetch(FetchDescriptor<StudySession>())
        let planned = all.filter { $0.status == .planned }
        #expect(created[0].status == .skipped)
        #expect(created[0].skipReason == "Too tired")
        #expect(planned.count == 3)
        #expect(sortedRaw(planned.map { $0.topic }) == sortedRaw(topics))
    }
}
