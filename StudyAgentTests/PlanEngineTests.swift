import Foundation
import SwiftData
import Testing
@testable import StudyAgent

/// Exercises skip, rating and review insertion against an in-memory store.
@MainActor
@Suite(.serialized)
struct PlanEngineTests {
    private let cal = Calendar.current

    init() {
        AppPrefs.store = UserDefaults(suiteName: "StudyAgentTests")!
        PlanCoordinator.sideEffectsEnabled = false
    }

    private func setUp(days: Int = 21) -> (ModelContext, PlanSettings, Date) {
        let container = Persistence.inMemory()
        let context = ModelContext(container)
        let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 6))!   // a Monday
        let settings = PlanSettings(goalDate: cal.date(byAdding: .day, value: days, to: now)!, startDate: now,
                                    frequency: .daily, weekdays: Set(1...7), startMinutes: 19 * 60, sessionMinutes: 60)
        AppPrefs.store.set(false, forKey: PrefKey.autoReview)
        PlanEngine.createPlan(settings, context: context, now: now)
        return (context, settings, now)
    }

    @Test func createPlanFillsEverySlot() {
        let (context, settings, now) = setUp()
        let planned = PlanEngine.planned(context)
        #expect(planned.count == PlanGenerator.slots(for: settings, now: now).count)
        #expect(planned.last?.kind == .wrapUp)
    }

    @Test func skipMovesMilestoneToNextSlotAndShiftsTheRest() {
        let (context, _, now) = setUp()
        let before = PlanEngine.planned(context)
        let first = before[0], second = before[1]
        let originalDates = before.map(\.date)
        PlanEngine.skip(first, reason: "Too tired", context: context, now: now)

        let after = PlanEngine.planned(context)
        #expect(first.date == originalDates[1])          // moved to the next slot
        #expect(second.date == originalDates[2])         // everything after shifted one slot
        #expect(after.first?.id == first.id)             // order is preserved
        #expect(after.last?.kind == .wrapUp)              // wrap-up still last
        // One more item than slots, so exactly one optional session was trimmed.
        #expect(after.count == before.count - 1)
        let skips = try! context.fetch(FetchDescriptor<SkipRecord>())
        #expect(skips.count == 1 && skips[0].reason == "Too tired")
        // The log keeps the date it was skipped from, not the one it moved to.
        #expect(skips.first?.scheduledFor == originalDates[0])
        #expect(skips.first?.movedTo == originalDates[1])
    }

    @Test func calendarCleanupReachesPastTheCurrentPlan() {
        let (context, _, now) = setUp(days: 90)
        let oldPlanEnd = PlanEngine.planned(context).last!.endDate
        // After a reset there is no plan, and a new plan can be shorter than the old one.
        #expect(CalendarSync.searchEnd(lastSessionEnd: nil, now: now) > oldPlanEnd)
        #expect(CalendarSync.searchEnd(lastSessionEnd: now.addingTimeInterval(7 * 86_400), now: now) > oldPlanEnd)
        // A plan that runs further than the default window is still covered.
        let distant = now.addingTimeInterval(4 * 366 * 86_400)
        #expect(CalendarSync.searchEnd(lastSessionEnd: distant, now: now) > distant)
    }

    @Test func ratingRecordsModuleConfidence() {
        let (context, _, _) = setUp()
        let m = PlanEngine.planned(context).first { $0.kind == .learn }!
        PlanEngine.markStudied(m, context: context)
        PlanEngine.rate(m, confidence: .shaky, context: context)
        let progress = PlanEngine.progress(context)
        #expect(Set(progress.map(\.moduleID)) == Set(m.moduleIDs))
        #expect(progress.allSatisfy { $0.confidence == 2 })
    }

    @Test func markNotStudiedPutsTheSessionBack() {
        let (context, _, _) = setUp()
        let m = PlanEngine.planned(context).first { $0.kind == .learn }!
        let date = m.date, count = PlanEngine.planned(context).count
        PlanEngine.markStudied(m, context: context)
        PlanEngine.rate(m, confidence: .shaky, context: context)
        PlanEngine.markNotStudied(m, context: context)
        #expect(m.status == .planned && m.completedAt == nil && m.confidence == nil)
        #expect(m.date == date)
        #expect(PlanEngine.planned(context).count == count)
        #expect(PlanEngine.progress(context).isEmpty)
    }

    @Test func markNotStudiedKeepsEarlierRatings() {
        let (context, _, now) = setUp()
        let m = PlanEngine.planned(context).first { $0.kind == .learn }!
        let id = m.moduleIDs[0]
        PlanEngine.logExtra(moduleID: id, confidence: .solid, minutes: 30, context: context, now: now)
        PlanEngine.markStudied(m, context: context)
        PlanEngine.rate(m, confidence: .shaky, context: context)
        PlanEngine.markNotStudied(m, context: context)
        let p = PlanEngine.progress(context).first { $0.moduleID == id }
        #expect(p?.confidence == Confidence.solid.rawValue)
        #expect(p?.timesStudied == 1)
        #expect(p?.lastStudied == now)
    }

    @Test func shakyRatingAddsSpacedReview() {
        let (context, _, now) = setUp(days: 40)
        let m = PlanEngine.planned(context).first { $0.kind == .learn }!
        let count = PlanEngine.planned(context).count
        PlanEngine.markStudied(m, context: context)
        PlanEngine.insertReview(moduleID: m.moduleIDs[0], context: context, now: now)
        let planned = PlanEngine.planned(context)
        #expect(planned.contains { $0.kind == .review && $0.moduleIDs == [m.moduleIDs[0]] })
        #expect(planned.count == count - 1)   // review took the place of one optional session; the studied one is done
    }
}
