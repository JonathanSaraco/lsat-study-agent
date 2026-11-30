import Foundation
import SwiftData

/// Builds, shuffles and updates the study schedule.
enum ScheduleEngine {
    private static var calendar: Calendar { .current }

    // MARK: - Pure helpers (unit tested)

    /// Shuffles topics while avoiding the same topic twice in a row whenever that is possible.
    static func shuffledTopics<G: RandomNumberGenerator>(
        _ topics: [StudyTopic],
        avoiding previous: StudyTopic? = nil,
        using generator: inout G
    ) -> [StudyTopic] {
        var counts: [StudyTopic: Int] = [:]
        for topic in topics { counts[topic, default: 0] += 1 }
        var result: [StudyTopic] = []
        var last = previous

        while result.count < topics.count {
            let remaining = topics.count - result.count
            let available = counts.filter { $0.value > 0 }.map { $0.key }.sorted { $0.rawValue < $1.rawValue }
            let candidates = available.filter { $0 != last }
            let pick: StudyTopic
            if candidates.isEmpty {
                pick = available[0]
            } else if let urgent = candidates.first(where: { (counts[$0] ?? 0) * 2 > remaining }) {
                pick = urgent   // must place it now or a repeat becomes unavoidable
            } else {
                pick = candidates[Int.random(in: 0..<candidates.count, using: &generator)]
            }
            counts[pick, default: 0] -= 1
            result.append(pick)
            last = pick
        }
        return result
    }

    static func slotDate(on day: Date, prefs: StudyPreferences) -> Date {
        calendar.date(bySettingHour: prefs.startMinutes / 60, minute: prefs.startMinutes % 60, second: 0, of: day) ?? day
    }

    /// Study slots for the next `days` days that are still in the future.
    static func studyDates(from start: Date, days: Int, prefs: StudyPreferences, now: Date = Date()) -> [Date] {
        let base = calendar.startOfDay(for: start)
        var result: [Date] = []
        for offset in 0..<max(days, 0) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: base) else { continue }
            guard prefs.studies(onWeekday: calendar.component(.weekday, from: day)) else { continue }
            let slot = slotDate(on: day, prefs: prefs)
            if slot > now { result.append(slot) }
        }
        return result
    }

    /// The next study slot on a later day than `date`.
    static func nextStudyDate(after date: Date, prefs: StudyPreferences) -> Date {
        let base = calendar.startOfDay(for: date)
        for offset in 1...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: base) else { continue }
            if prefs.studies(onWeekday: calendar.component(.weekday, from: day)) {
                return slotDate(on: day, prefs: prefs)
            }
        }
        return calendar.date(byAdding: .day, value: 1, to: date) ?? date
    }

    // MARK: - Actions

    @MainActor
    private static func allSessions(_ context: ModelContext) -> [StudySession] {
        let descriptor = FetchDescriptor<StudySession>(sortBy: [SortDescriptor(\.date)])
        return (try? context.fetch(descriptor)) ?? []
    }

    @MainActor
    private static func refreshNotifications(_ context: ModelContext) {
        Task { @MainActor in
            await NotificationManager.shared.rescheduleAll(context: context)
        }
    }

    /// Replaces all upcoming planned sessions with a fresh, shuffled schedule.
    @MainActor
    static func rebuild(context: ModelContext, prefs: StudyPreferences = .load(), days: Int = 28,
                        now: Date = Date(), reschedule: Bool = true) {
        let all = allSessions(context)
        let startOfToday = calendar.startOfDay(for: now)
        for session in all where session.status == .planned && session.date >= startOfToday {
            context.delete(session)
        }
        let busyDays = Set(all.filter { $0.status != .planned }.map { calendar.startOfDay(for: $0.date) })
        let dates = studyDates(from: now, days: days, prefs: prefs, now: now)
            .filter { !busyDays.contains(calendar.startOfDay(for: $0)) }

        var mix: [StudyTopic] = []
        while mix.count < dates.count { mix += StudyTopic.weeklyMix }
        var generator = SystemRandomNumberGenerator()
        let topics = shuffledTopics(Array(mix.prefix(dates.count)), using: &generator)

        for (date, topic) in zip(dates, topics) {
            context.insert(StudySession(date: date, durationMinutes: prefs.sessionMinutes, topic: topic))
        }
        try? context.save()
        if reschedule { refreshNotifications(context) }
    }

    /// Reshuffles the topics of all upcoming planned sessions.
    @MainActor
    static func shuffleUpcoming(context: ModelContext, now: Date = Date(), reschedule: Bool = true) {
        let upcoming = allSessions(context).filter { $0.status == .planned && $0.date > now }
        var generator = SystemRandomNumberGenerator()
        let topics = shuffledTopics(upcoming.map { $0.topic }, using: &generator)
        for (session, topic) in zip(upcoming, topics) { session.topic = topic }
        try? context.save()
        if reschedule { refreshNotifications(context) }
    }

    /// Skips a session, records why, and shuffles everything after it.
    /// The skipped topic is not lost: it is added back to the pool and one new slot is appended at the end.
    @MainActor
    static func skip(sessionID: UUID, reason: String, context: ModelContext,
                     prefs: StudyPreferences = .load(), reschedule: Bool = true) {
        let all = allSessions(context)
        guard let session = all.first(where: { $0.id == sessionID }), session.status == .planned else { return }

        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        session.status = .skipped
        session.skipReason = trimmed.isEmpty ? "No reason given" : trimmed
        session.skippedAt = Date()

        var future = all.filter { $0.status == .planned && $0.id != session.id && $0.date > session.date }
            .sorted { $0.date < $1.date }

        var generator = SystemRandomNumberGenerator()
        let pool = shuffledTopics(future.map { $0.topic } + [session.topic], using: &generator)

        let anchor = future.last?.date ?? session.date
        let extra = StudySession(date: nextStudyDate(after: anchor, prefs: prefs),
                                 durationMinutes: prefs.sessionMinutes, topic: session.topic)
        context.insert(extra)
        future.append(extra)

        for (slot, topic) in zip(future, pool) { slot.topic = topic }
        try? context.save()
        if reschedule { refreshNotifications(context) }
    }

    @MainActor
    static func markCompleted(_ session: StudySession, context: ModelContext, reschedule: Bool = true) {
        session.status = .completed
        try? context.save()
        if reschedule { refreshNotifications(context) }
    }
}
