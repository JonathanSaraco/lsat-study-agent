import Foundation
import Testing
@testable import LSATStudyAgent

struct CurriculumTests {
    @Test func loadsWithUniqueModuleIDs() throws {
        let c = try Curriculum.load()
        let ids = c.allModules.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(c.learningModules.count > 40)
        for m in c.allModules {
            #expect(c.section(forModule: m.id) != nil, "module \(m.id) has no section")
            for s in m.sources { #expect(c.source(s) != nil, "unknown source \(s) in \(m.id)") }
        }
    }

    @Test func picksFormatByTestDate() throws {
        let c = try Curriculum.load()
        let june = Curriculum.dayFormatter.date(from: "2027-06-09")!
        let august = Curriculum.dayFormatter.date(from: "2027-08-11")!
        #expect(c.format(for: june)?.id == "four-section")
        #expect(c.format(for: august)?.id == "three-section")
    }
}

struct PlanGeneratorTests {
    let curriculum = try! Curriculum.load()

    @Test(arguments: [1, 2, 3, 5, 8, 12, 20, 26, 40, 60, 90, 120, 200])
    func buildsExactlyOneItemPerSlot(n: Int) {
        let p = PlanGenerator.build(sessionCount: n, sessionMinutes: 60, curriculum: curriculum)
        #expect(p.items.count == n)
    }

    @Test func taperIsLastAndDiagnosticFirst() {
        let p = PlanGenerator.build(sessionCount: 50, sessionMinutes: 60, curriculum: curriculum)
        #expect(p.items.first?.kind == .diagnostic)
        #expect(p.items.last?.kind == .taper)
        #expect(p.items.dropLast().last?.kind == .blindReview)
    }

    @Test func fewSessionsPackEveryCoreTopic() {
        let p = PlanGenerator.build(sessionCount: 12, sessionMinutes: 60, curriculum: curriculum)
        #expect(p.depth == .condensed)
        let scheduled = Set(p.items.flatMap(\.moduleIDs))
        for core in curriculum.learningModules where core.tier == .core {
            #expect(scheduled.contains(core.id), "\(core.id) missing")
        }
        // Packed sessions stay within one section.
        for item in p.items where item.kind == .learn {
            #expect(Set(item.moduleIDs.map { $0.split(separator: ".")[0] }).count == 1)
        }
    }

    @Test func moreSessionsMeansMoreDepth() {
        let order: [PlanDepth] = [.condensed, .core, .standard, .comprehensive, .mastery]
        var last = -1
        for n in [10, 40, 60, 90, 160] {
            let p = PlanGenerator.build(sessionCount: n, sessionMinutes: 60, curriculum: curriculum)
            let rank = order.firstIndex(of: p.depth)!
            #expect(rank >= last, "depth went down at n=\(n)")
            last = rank
        }
        #expect(PlanGenerator.build(sessionCount: 160, sessionMinutes: 60, curriculum: curriculum).depth == .mastery)
    }

    @Test func interleavesSectionsRoughlyTwoToOne() {
        let core = curriculum.learningModules.filter { $0.tier == .core }
        let ordered = PlanGenerator.interleave(core, curriculum)
        let firstNine = ordered.prefix(9).map(\.sectionID)
        #expect(firstNine.filter { $0 == "lr" }.count == 6)
        #expect(firstNine.filter { $0 == "rc" }.count == 3)
    }

    @Test func coveredModulesAreNotRescheduled() {
        let p = PlanGenerator.build(sessionCount: 60, sessionMinutes: 60, curriculum: curriculum, covered: ["lr.anatomy"])
        #expect(!p.items.flatMap(\.moduleIDs).contains("lr.anatomy"))
    }

    @Test func slotsRespectWeekdaysAndStopBeforeTest() {
        let cal = Calendar.current
        let monday = cal.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 6))!
        let test = cal.date(from: DateComponents(year: 2027, month: 3, day: 15, hour: 8))!
        let settings = PlanSettings(testDate: test, startDate: monday, frequency: .threePerWeek,
                                    weekdays: [2, 4, 6], startMinutes: 19 * 60, sessionMinutes: 60)
        let slots = PlanGenerator.slots(for: settings, now: monday)
        #expect(slots.count == 6)   // Mon/Wed/Fri for two weeks; test day itself excluded
        #expect(slots.allSatisfy { [2, 4, 6].contains(cal.component(.weekday, from: $0)) })
        #expect(slots.allSatisfy { $0 < test })
        let after = PlanGenerator.slots(for: settings, now: monday, after: slots[0])
        #expect(after.first == slots[1])
    }
}

struct ReflowTests {
    private func entry(_ p: Int, _ kind: MilestoneKind = .learn, _ ids: [String] = ["x"]) -> PlanGenerator.ReflowEntry {
        .init(id: UUID(), priority: p, kind: kind, moduleIDs: ids)
    }

    @Test func fitsWithoutChangesWhenThereIsRoom() {
        let items = [entry(6), entry(2), entry(7, .taper)]
        let r = PlanGenerator.reflow(items, slotCount: 5)
        #expect(r.kept == items)
        #expect(r.dropped.isEmpty)
    }

    @Test func dropsLowestPriorityLatestFirst() {
        let a = entry(0), b = entry(0), core = entry(6), taper = entry(7, .taper)
        let r = PlanGenerator.reflow([a, core, b, taper], slotCount: 3)
        #expect(r.dropped == [b.id])
        #expect(r.kept.map(\.id) == [a.id, core.id, taper.id])
    }

    @Test func mergesCoreSessionsWhenNothingElseCanGo() {
        let a = entry(6, .learn, ["lr.a"]), b = entry(6, .learn, ["lr.b"]), taper = entry(7, .taper)
        let r = PlanGenerator.reflow([a, b, taper], slotCount: 2)
        #expect(r.kept.count == 2)
        #expect(r.kept[0].moduleIDs == ["lr.a", "lr.b"])
        #expect(r.merged[a.id] == ["lr.a", "lr.b"])
        #expect(r.kept.last?.kind == .taper)
    }
}

struct RecommenderTests {
    @Test func picksWeakestSectionThenWeakestTopic() {
        let snapshot = ProgressSnapshot(
            confidence: ["lr.flaw-questions": 3, "lr.strengthen": 4, "rc.inference": 1, "rc.detail": 2],
            lastStudied: [:], upcomingModuleIDs: [], daysToTest: 30)
        let rec = Recommender.recommend(snapshot)
        #expect(rec?.sectionID == "rc")
        #expect(rec?.moduleID == "rc.inference")
        #expect(rec?.alternatives == ["rc.detail"])
    }

    @Test func suggestsNextTopicWhenNothingIsRated() {
        let snapshot = ProgressSnapshot(confidence: [:], lastStudied: [:], upcomingModuleIDs: ["test.full-pt", "lr.causal"], daysToTest: 30)
        #expect(Recommender.recommend(snapshot)?.moduleID == "lr.causal")
    }

    @Test func suggestsTimedSetWhenEverythingIsMastered() {
        let snapshot = ProgressSnapshot(confidence: ["lr.causal": 4, "rc.inference": 4], lastStudied: [:], upcomingModuleIDs: [], daysToTest: 30)
        let rec = Recommender.recommend(snapshot)
        #expect(rec?.moduleID == "lr.timed-sets")
    }
}
