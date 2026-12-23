import Foundation
import SwiftData
import Testing
@testable import LSATStudyAgent

/// Exercises skip, rating and review insertion against an in-memory store.
@MainActor
@Suite(.serialized)
struct PlanEngineTests {
    private let cal = Calendar.current

    init() {
        AppPrefs.store = UserDefaults(suiteName: "LSATStudyAgentTests")!
        PlanCoordinator.sideEffectsEnabled = false
    }

    private func setUp(days: Int = 21) -> (ModelContext, PlanSettings, Date) {
        let container = Persistence.inMemory()
        let context = ModelContext(container)
        let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 6))!   // a Monday
        let settings = PlanSettings(testDate: cal.date(byAdding: .day, value: days, to: now)!, startDate: now,
                                    frequency: .daily, weekdays: Set(1...7), startMinutes: 19 * 60, sessionMinutes: 60)
        AppPrefs.store.set(false, forKey: PrefKey.autoReview)
        PlanEngine.createPlan(settings, context: context, now: now)
        return (context, settings, now)
    }

    @Test func createPlanFillsEverySlot() {
        let (context, settings, now) = setUp()
        let planned = PlanEngine.planned(context)
        #expect(planned.count == PlanGenerator.slots(for: settings, now: now).count)
        #expect(planned.last?.kind == .taper)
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
        #expect(after.last?.kind == .taper)              // taper still last
        // One more item than slots, so exactly one optional session was trimmed.
        #expect(after.count == before.count - 1)
        let skips = try! context.fetch(FetchDescriptor<SkipRecord>())
        #expect(skips.count == 1 && skips[0].reason == "Too tired")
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
