import EventKit
import Foundation
import SwiftData

/// Mirrors the plan into a dedicated "Study Agent" calendar (iCloud when available), so it shows on every Apple device.
/// The app only ever touches events in that calendar.
@MainActor
final class CalendarSync {
    static let shared = CalendarSync()

    private let store = EKEventStore()
    private let calendarIDKey = "calendarSync.calendarID"
    private(set) var lastError: String?

    var isAuthorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func sync(_ context: ModelContext, now: Date = Date()) async {
        guard AppPrefs.calendarSync, isAuthorized else { return }
        do {
            let calendar = try studyCalendar()
            let windowStart = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
            let milestones = PlanEngine.milestones(context).filter { $0.status != .dropped && $0.date >= windowStart }
            let predicate = store.predicateForEvents(withStart: windowStart,
                                                     end: Self.searchEnd(lastSessionEnd: milestones.last?.endDate, now: now),
                                                     calendars: [calendar])
            let existing = store.events(matching: predicate)
            var keep = Set<String>()

            for m in milestones {
                let event = m.calendarEventID.flatMap { store.event(withIdentifier: $0) }
                    .flatMap { $0.calendar?.calendarIdentifier == calendar.calendarIdentifier ? $0 : nil }
                    ?? EKEvent(eventStore: store)
                configure(event, for: m, calendar: calendar)
                try store.save(event, span: .thisEvent, commit: true)
                if let id = event.eventIdentifier {
                    m.calendarEventID = id
                    keep.insert(id)
                }
            }
            for event in existing where !keep.contains(event.eventIdentifier ?? "") {
                try store.remove(event, span: .thisEvent, commit: true)
            }
            try context.save()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// How far ahead to look for events that no longer match a session. It reaches well past the current plan, because
    /// a reset or a shorter plan can leave later events behind. EventKit searches at most four years at a time.
    static func searchEnd(lastSessionEnd: Date?, now: Date) -> Date {
        let farAhead = Calendar.current.date(byAdding: .year, value: 3, to: now) ?? now
        return max(farAhead, (lastSessionEnd ?? now).addingTimeInterval(86_400))
    }

    /// Deletes the Study Agent calendar and everything in it.
    func removeStudyCalendar(_ context: ModelContext) {
        if let id = UserDefaults.standard.string(forKey: calendarIDKey), let cal = store.calendar(withIdentifier: id) {
            try? store.removeCalendar(cal, commit: true)
        }
        UserDefaults.standard.removeObject(forKey: calendarIDKey)
        for m in PlanEngine.milestones(context) { m.calendarEventID = nil }
        try? context.save()
    }

    private func studyCalendar() throws -> EKCalendar {
        if let id = UserDefaults.standard.string(forKey: calendarIDKey), let cal = store.calendar(withIdentifier: id) {
            return cal
        }
        let cal = EKCalendar(for: .event, eventStore: store)
        cal.title = "Study Agent"
        cal.cgColor = CGColor(red: 0.36, green: 0.35, blue: 0.95, alpha: 1)
        let sources = store.sources
        cal.source = sources.first { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") }
            ?? store.defaultCalendarForNewEvents?.source
            ?? sources.first { $0.sourceType == .local }
            ?? sources.first
        try store.saveCalendar(cal, commit: true)
        UserDefaults.standard.set(cal.calendarIdentifier, forKey: calendarIDKey)
        return cal
    }

    private func configure(_ event: EKEvent, for m: Milestone, calendar: EKCalendar) {
        event.calendar = calendar
        event.title = m.status == .completed ? "✓ \(m.title)" : "\(Curriculum.shared.shortName) · \(m.title)"
        event.startDate = m.date
        event.endDate = m.endDate
        event.url = URL(string: "studyagent://milestone/\(m.id.uuidString)")
        var notes = m.modules.map { module in
            let links = (module.resources ?? []).compactMap { r in r.link.map { "  \(r.title): \($0.absoluteString)" } }
            return (["• \(module.title): \(module.summary)"] + links + ["  Do: \(module.drill)"]).joined(separator: "\n")
        }.joined(separator: "\n")
        if m.kind == .review && m.moduleIDs.isEmpty { notes = "Targeted review. The app picks your weakest topic the day before." }
        notes += "\n\nMark it Studied or Skip in Study Agent. Skipping moves it to your next session and shifts the rest."
        event.notes = notes
        event.alarms = AppPrefs.calendarAlerts && m.status == .planned
            ? [EKAlarm(relativeOffset: -Double(AppPrefs.leadMinutes) * 60)] : nil
    }
}
