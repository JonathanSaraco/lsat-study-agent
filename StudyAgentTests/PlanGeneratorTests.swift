import Foundation
import Testing
@testable import StudyAgent

/// A small made-up subject, so the tests check the planner's rules rather than any particular curriculum.
enum Fixture {
    static func module(_ id: String, _ tier: ModuleTier = .core, role: ModuleRole? = nil, weight: Int = 3, minutes: Int = 60) -> StudyModule {
        StudyModule(id: id, title: id, summary: "", tier: tier, role: role, minutes: minutes, weight: weight, frequency: nil,
                    concepts: [], strategies: [], traps: [], drill: "", sources: [])
    }

    static func section(_ id: String, weight: Double, _ modules: [StudyModule]) -> CurriculumSection {
        CurriculumSection(id: id, name: id.capitalized, shortName: id, symbol: "book", color: nil, weight: weight, summary: "",
                          units: [CurriculumUnit(id: "\(id)-unit", name: id, summary: "", modules: modules)])
    }

    static func curriculum(_ sections: [CurriculumSection]) -> Curriculum {
        Curriculum(version: 1, name: "Baking", shortName: "Bake", summary: "Bread and cakes.", lastReviewed: "2026-12-26", disclaimer: nil,
                   goal: StudyGoal(name: "your baking exam", dayTitle: "Exam day", dateNote: nil, dates: nil),
                   sources: [], infoPages: nil, sections: sections)
    }

    /// Numbered topics such as "bread.core1".
    static func topics(_ section: String, _ name: String, _ tier: ModuleTier, count: Int) -> [StudyModule] {
        (1...count).map { module("\(section).\(name)\($0)", tier) }
    }

    /// Bread carries about twice the weight of cake. Six core and three extended topics each, and one deep dive.
    static let baking: Curriculum = {
        var bread = topics("bread", "core", .core, count: 6)
        bread += topics("bread", "ext", .extended, count: 3)
        bread += topics("bread", "deep", .deep, count: 1)
        bread.append(module("bread.practice", .extended, role: .practice))
        var cake = topics("cake", "core", .core, count: 6)
        cake += topics("cake", "ext", .extended, count: 3)
        cake.append(module("cake.practice", .extended, role: .practice))
        let exam = [
            module("exam.bake", role: .project, minutes: 120),
            module("exam.full", .activity, role: .checkpoint, minutes: 165),
            module("exam.review", .activity, role: .checkpointReview, minutes: 90),
            module("exam.final", .activity, role: .wrapUp, minutes: 45)
        ]
        return curriculum([section("bread", weight: 0.65, bread), section("cake", weight: 0.35, cake), section("exam", weight: 0, exam)])
    }()

    /// Topics only: no practice, projects, checkpoints or wrap-up.
    static let topicsOnly = curriculum([section("bread", weight: 1, topics("bread", "core", .core, count: 4))])
}

private final class TestBundleToken {}

struct CurriculumTests {
    @Test func bundledCurriculumIsUsable() throws {
        let c = try Curriculum.loadBundled()
        #expect(c.problems().isEmpty)
        #expect(c.learningModules.count > 20)
    }

    @Test func lsatCurriculumIsUsable() throws {
        let c = try Self.lsat()
        #expect(c.name == "LSAT")
        #expect(c.learningModules.count == 50)
        #expect(c.module(role: .checkpoint) != nil && c.practiceModule(in: "lr") != nil && c.practiceModule(in: "rc") != nil)
    }

    /// A topic with nothing to learn it from is just a list of terms.
    @Test func everyTopicLinksToSomethingToLearnFrom() throws {
        for c in [try Curriculum.loadBundled(), try Self.lsat()] {
            for m in c.learningModules {
                #expect(m.resources?.contains { $0.link != nil } == true, "\(c.name): \(m.id) has no link")
            }
        }
    }

    @Test func rejectsResourceLinksThatAreNotWebAddresses() {
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "not a link"] {
            var m = Fixture.module("a.one")
            m.resources = [LearningResource(kind: .read, title: "Bad", url: bad)]
            #expect(!Fixture.curriculum([Fixture.section("a", weight: 1, [m])]).problems().isEmpty)
        }
    }

    /// Bundled with the tests only, not the app.
    private static func lsat() throws -> Curriculum {
        let url = try #require(Bundle(for: TestBundleToken.self).url(forResource: "LSAT", withExtension: "json"))
        return try Curriculum.decode(Data(contentsOf: url))
    }

    @Test func survivesEncodingAndDecoding() throws {
        let copy = try Curriculum.decode(JSONEncoder().encode(Fixture.baking))
        #expect(copy.allModules == Fixture.baking.allModules)
        #expect(copy.goal == Fixture.baking.goal)
    }

    @Test func rejectsCurriculaThePlannerCannotUse() throws {
        #expect(!Fixture.curriculum([]).problems().isEmpty)
        #expect(!Fixture.curriculum([Fixture.section("a", weight: 0, [Fixture.module("a.one")])]).problems().isEmpty)
        #expect(!Fixture.curriculum([Fixture.section("a", weight: 1, [Fixture.module("a.one"), Fixture.module("a.one")])]).problems().isEmpty)
        #expect(!Fixture.curriculum([Fixture.section("a", weight: 1, [Fixture.module("b.one")])]).problems().isEmpty)
        let bad = try JSONEncoder().encode(Fixture.curriculum([]))
        #expect(throws: CurriculumError.self) { try Curriculum.decode(bad) }
    }

    @Test func projectsAndCheckpointsAreNotTopics() {
        let ids = Fixture.baking.learningModules.map(\.id)
        #expect(ids.count == 19)
        #expect(!ids.contains { $0.hasPrefix("exam.") || $0.hasSuffix(".practice") })
    }
}

struct PlanGeneratorTests {
    let curriculum = Fixture.baking

    @Test(arguments: [1, 2, 3, 5, 8, 12, 20, 26, 40, 60, 90, 120, 200])
    func buildsExactlyOneItemPerSlot(n: Int) {
        let p = PlanGenerator.build(sessionCount: n, sessionMinutes: 60, curriculum: curriculum)
        #expect(p.items.count == n)
    }

    @Test func wrapUpIsLastAndBaselineFirst() {
        let p = PlanGenerator.build(sessionCount: 50, sessionMinutes: 60, curriculum: curriculum)
        #expect(p.items.first?.kind == .baseline)
        #expect(p.items.last?.kind == .wrapUp)
        #expect(p.items.dropLast().last?.kind == .checkpointReview)
    }

    @Test(arguments: [1, 2, 3, 5, 8, 12, 20, 26, 40, 60, 90, 120, 200])
    func worksForACurriculumWithOnlyTopics(n: Int) {
        let p = PlanGenerator.build(sessionCount: n, sessionMinutes: 60, curriculum: Fixture.topicsOnly)
        #expect(p.items.count == n)
        #expect(p.items.allSatisfy { [.learn, .review, .wrapUp].contains($0.kind) })
    }

    @Test func extraPracticeFollowsSectionWeight() {
        let items = PlanGenerator.filler(count: 50, minutes: 60, curriculum: curriculum)
        let bread = items.filter { $0.moduleIDs == ["bread.practice"] }.count
        let cake = items.filter { $0.moduleIDs == ["cake.practice"] }.count
        #expect(items.filter { $0.kind == .review }.count == 20)
        #expect(bread + cake == 30)
        #expect(bread > cake)
    }

    @Test func fewSessionsPackEveryCoreTopic() {
        let p = PlanGenerator.build(sessionCount: 10, sessionMinutes: 60, curriculum: curriculum)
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
        for n in [6, 18, 22, 30, 90] {
            let p = PlanGenerator.build(sessionCount: n, sessionMinutes: 60, curriculum: curriculum)
            let rank = order.firstIndex(of: p.depth)!
            #expect(rank >= last, "depth went down at n=\(n)")
            last = rank
        }
        #expect(PlanGenerator.build(sessionCount: 90, sessionMinutes: 60, curriculum: curriculum).depth == .mastery)
    }

    @Test func interleavesSectionsRoughlyTwoToOne() {
        let core = curriculum.learningModules.filter { $0.tier == .core }
        let ordered = PlanGenerator.interleave(core, curriculum)
        let firstNine = ordered.prefix(9).map(\.sectionID)
        #expect(firstNine.filter { $0 == "bread" }.count == 6)
        #expect(firstNine.filter { $0 == "cake" }.count == 3)
    }

    @Test func coveredModulesAreNotRescheduled() {
        let p = PlanGenerator.build(sessionCount: 60, sessionMinutes: 60, curriculum: curriculum, covered: ["bread.core1"])
        #expect(!p.items.flatMap(\.moduleIDs).contains("bread.core1"))
    }

    @Test func slotsRespectWeekdaysAndStopBeforeTheGoal() {
        let cal = Calendar.current
        let monday = cal.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 6))!
        let goal = cal.date(from: DateComponents(year: 2027, month: 3, day: 15, hour: 8))!
        let settings = PlanSettings(goalDate: goal, startDate: monday, frequency: .threePerWeek,
                                    weekdays: [2, 4, 6], startMinutes: 19 * 60, sessionMinutes: 60)
        let slots = PlanGenerator.slots(for: settings, now: monday)
        #expect(slots.count == 6)   // Mon/Wed/Fri for two weeks; goal day itself excluded
        #expect(slots.allSatisfy { [2, 4, 6].contains(cal.component(.weekday, from: $0)) })
        #expect(slots.allSatisfy { $0 < goal })
        let after = PlanGenerator.slots(for: settings, now: monday, after: slots[0])
        #expect(after.first == slots[1])
    }
}

struct ReflowTests {
    private func entry(_ p: Int, _ kind: MilestoneKind = .learn, _ ids: [String] = ["x"]) -> PlanGenerator.ReflowEntry {
        .init(id: UUID(), priority: p, kind: kind, moduleIDs: ids)
    }

    @Test func fitsWithoutChangesWhenThereIsRoom() {
        let items = [entry(6), entry(2), entry(7, .wrapUp)]
        let r = PlanGenerator.reflow(items, slotCount: 5)
        #expect(r.kept == items)
        #expect(r.dropped.isEmpty)
    }

    @Test func dropsLowestPriorityLatestFirst() {
        let a = entry(0), b = entry(0), core = entry(6), last = entry(7, .wrapUp)
        let r = PlanGenerator.reflow([a, core, b, last], slotCount: 3)
        #expect(r.dropped == [b.id])
        #expect(r.kept.map(\.id) == [a.id, core.id, last.id])
    }

    @Test func mergesCoreSessionsWhenNothingElseCanGo() {
        let a = entry(6, .learn, ["bread.a"]), b = entry(6, .learn, ["bread.b"]), last = entry(7, .wrapUp)
        let r = PlanGenerator.reflow([a, b, last], slotCount: 2)
        #expect(r.kept.count == 2)
        #expect(r.kept[0].moduleIDs == ["bread.a", "bread.b"])
        #expect(r.merged[a.id] == ["bread.a", "bread.b"])
        #expect(r.kept.last?.kind == .wrapUp)
    }
}

struct RecommenderTests {
    private func snapshot(_ confidence: [String: Int], upcoming: [String] = []) -> ProgressSnapshot {
        ProgressSnapshot(confidence: confidence, lastStudied: [:], upcomingModuleIDs: upcoming, daysToGoal: 30)
    }

    @Test func picksWeakestSectionThenWeakestTopic() {
        let rec = Recommender.recommend(snapshot(["bread.core1": 3, "bread.core2": 4, "cake.core1": 1, "cake.core2": 2]),
                                        curriculum: Fixture.baking)
        #expect(rec?.sectionID == "cake")
        #expect(rec?.moduleID == "cake.core1")
        #expect(rec?.alternatives == ["cake.core2"])
    }

    @Test func suggestsNextTopicWhenNothingIsRated() {
        let rec = Recommender.recommend(snapshot([:], upcoming: ["exam.full", "bread.core2"]), curriculum: Fixture.baking)
        #expect(rec?.moduleID == "bread.core2")
    }

    @Test func suggestsPracticeWhenEverythingIsMastered() {
        let rec = Recommender.recommend(snapshot(["bread.core1": 4, "cake.core1": 4]), curriculum: Fixture.baking)
        #expect(rec?.moduleID == "bread.practice")
    }
}

struct TutorPromptTests {
    @Test func promptComesFromTheCurriculum() {
        let prompt = TutorService.systemPrompt(for: "bread.core1", curriculum: Fixture.baking)
        #expect(prompt.contains("Baking"))
        #expect(prompt.contains("your baking exam"))
        #expect(prompt.contains("bread.core1"))
    }

    @Test func needsAQuestionAndAnAnswer() {
        var q = TutorQuestion()
        q.answer = "Yeast"
        #expect(!q.isReady)
        q.question = "What makes bread rise?"
        #expect(q.isReady)
    }
}
