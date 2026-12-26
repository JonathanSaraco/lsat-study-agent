import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query(sort: \Milestone.date) private var milestones: [Milestone]
    @Query private var progress: [ModuleProgress]
    @State private var showCheckIn = false
    @State private var showSettings = false

    private var calendar: Calendar { .current }
    private var planned: [Milestone] { milestones.filter { $0.status == .planned && !$0.isExtra } }
    private var next: Milestone? { planned.first { $0.endDate >= Date() } }
    private var overdue: [Milestone] { planned.filter { $0.needsCheckIn() } }
    private var unrated: [Milestone] { milestones.filter { $0.status == .completed && $0.confidence == nil } }
    private var settings: PlanSettings? { PlanSettings.load() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if let m = unrated.last { rateBanner(m) }
                    if let current = overdue.last {
                        HeroCard(milestone: current, checkIn: true)
                        if overdue.count > 1 { moreCheckIns }
                        if let next { upNextCard(next) }
                    } else if let next {
                        HeroCard(milestone: next)
                    } else {
                        finishedCard
                    }
                    ExtraStudyCard()
                    weekStrip
                    if !progress.isEmpty { SectionConfidenceCard(progress: progress) }
                    upcomingList
                }
                .pageColumn()
            }
            .background(Color.appBackground)
            .navigationTitle("Today")
            .inlineTitle()
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .primaryAction) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                #endif
            }
            .sheet(isPresented: $showCheckIn) { CheckInSheet() }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView()
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } } }
                }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        let total = milestones.filter { !$0.isExtra && $0.status != .dropped }.count
        let done = milestones.filter { !$0.isExtra && $0.status == .completed }.count
        let days = settings.map { max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: $0.goalDate)).day ?? 0) }
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(greeting).font(.largeTitle.bold())
                if let days, let s = settings {
                    Text(days == 0 ? "\(Curriculum.shared.goal.dayTitle). You've got this." :
                            "\(days) day\(days == 1 ? "" : "s") to \(Curriculum.shared.goal.name) · \(s.goalDate.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                let streak = StudyStreak.count(milestones)
                if streak > 0 {
                    Label("\(streak)-session streak", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                }
            }
            Spacer()
            ZStack {
                ProgressRing(progress: total == 0 ? 0 : Double(done) / Double(total), lineWidth: 9)
                VStack(spacing: 0) {
                    Text(total == 0 ? "–" : "\(Int(Double(done) / Double(total) * 100))%")
                        .font(.system(.headline, design: .rounded))
                    Text("plan").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 74, height: 74)
        }
    }

    private var greeting: String {
        switch calendar.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    // MARK: Banners

    private var moreCheckIns: some View {
        Button { showCheckIn = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(.orange)
                Text("\(overdue.count - 1) earlier session\(overdue.count == 2 ? "" : "s") also need\(overdue.count == 2 ? "s" : "") a check-in")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func upNextCard(_ m: Milestone) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Up next").font(.caption.weight(.bold)).textCase(.uppercase).foregroundStyle(.secondary)
            Button { router.focusedMilestoneID = m.id } label: {
                MilestoneRow(milestone: m, showsDay: true)
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    private func rateBanner(_ m: Milestone) -> some View {
        Button { router.ratingMilestoneID = m.id } label: {
            HStack(spacing: 12) {
                Image(systemName: "star.bubble.fill").font(.title2).foregroundStyle(Color.brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rate \(m.title)").font(.headline)
                    Text("How confident do you feel about it?").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var finishedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(settings == nil ? "No plan yet" : "Nothing left on your plan", systemImage: "flag.checkered")
                .font(.headline)
            Text(settings == nil ? "Set your goal date and schedule to build a plan."
                 : "You've worked through every session. Use \"Study something extra\" or rebuild the plan for a new goal date.")
                .foregroundStyle(.secondary)
            Button("Plan settings") { router.tab = .plan }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Week

    private var weekStrip: some View {
        let start = calendar.startOfDay(for: Date())
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                WeekDayCell(day: day, milestones: milestones.filter { calendar.isDate($0.date, inSameDayAs: day) && $0.status != .dropped })
            }
        }
        .card(padding: 10)
    }

    private var upcomingList: some View {
        let items = Array(planned.filter { $0.id != next?.id && $0.date > Date() }.prefix(5))
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Coming up", trailing: planned.count > 1 ? "\(planned.count) planned" : nil)
            if items.isEmpty {
                Text("Nothing else scheduled.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).card()
            } else {
                VStack(spacing: 0) {
                    ForEach(items) { m in
                        Button { router.focusedMilestoneID = m.id } label: { MilestoneRow(milestone: m, showsDay: true) }
                            .buttonStyle(.plain)
                        if m.id != items.last?.id { Divider().padding(.leading, 50) }
                    }
                }
                .card(padding: 12)
            }
        }
    }
}

// MARK: - Hero card

struct HeroCard: View {
    let milestone: Milestone
    /// The session already happened and is waiting for "did you study it?".
    var checkIn = false
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router

    private var isNow: Bool { milestone.date <= Date().addingTimeInterval(30 * 60) }
    private var label: String { checkIn ? "Did you study this?" : (isNow ? "Now" : "Up next") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(label).font(.caption.weight(.bold)).textCase(.uppercase).opacity(0.85)
                Spacer()
                Text(milestone.kind.title).font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.white.opacity(0.2), in: Capsule())
            }
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: milestone.kind.symbol).font(.system(size: 30, weight: .semibold))
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(milestone.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    Text("\(milestone.date.relativeDayTitle) · \(milestone.date.shortTime) · \(milestone.durationMinutes) min")
                        .font(.subheadline).opacity(0.9)
                }
            }
            if let module = milestone.modules.first {
                Text(module.drill).font(.callout).opacity(0.92).fixedSize(horizontal: false, vertical: true)
                if let first = module.resources?.first, let link = first.link {
                    Link(destination: link) {
                        Label("Start with: \(first.title)", systemImage: first.kind.symbol)
                            .font(.callout.weight(.semibold)).underline().multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(.white)
                }
            } else if milestone.kind == .review {
                Text("I'll pick your weakest topic for this one.").font(.callout).opacity(0.92)
            }
            HStack(spacing: 10) {
                Button {
                    PlanEngine.markStudied(milestone, context: context)
                    router.ratingMilestoneID = milestone.id
                } label: {
                    Label("Studied", systemImage: "checkmark")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(Color.white, in: Capsule())
                        .foregroundStyle(SectionStyle.color(milestone.sectionID))
                }
                .buttonStyle(.plain)
                Button { router.skipMilestoneID = milestone.id } label: {
                    Label("Skip", systemImage: "forward.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(Color.white.opacity(0.22), in: Capsule())
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                Button { router.focusedMilestoneID = milestone.id } label: {
                    Image(systemName: "info").font(.headline).frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.22), in: Circle()).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SectionStyle.gradient(milestone.sectionID), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: SectionStyle.color(milestone.sectionID).opacity(0.35), radius: 16, y: 8)
    }
}

// MARK: - Extra study

struct ExtraStudyCard: View {
    @Environment(\.modelContext) private var context
    @Query private var progress: [ModuleProgress]
    @State private var aiPick: StudyRecommendation?
    @State private var asking = false
    @State private var studying: StudyModule?

    private var recommendation: StudyRecommendation? {
        aiPick ?? Recommender.recommend(PlanEngine.snapshot(context))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Study something extra", systemImage: "plus.circle.fill").font(.headline)
                Spacer()
                if let r = recommendation { Pill(text: r.source, color: .secondary) }
            }
            if let r = recommendation, let module = r.module {
                HStack(alignment: .top, spacing: 12) {
                    SectionBadge(sectionID: r.sectionID, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(module.title).font(.title3.weight(.semibold))
                        Text(r.reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Button { studying = module } label: { Label("Study this now", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent).tint(SectionStyle.color(r.sectionID))
                    if AIService.isEnabled {
                        Button {
                            asking = true
                            Task {
                                aiPick = await LLMStudyAdvisor().recommendExtra(PlanEngine.snapshot(context))
                                asking = false
                            }
                        } label: {
                            if asking { ProgressView().controlSize(.small) } else { Label("Ask AI", systemImage: "sparkles") }
                        }
                        .buttonStyle(.bordered)
                        .disabled(asking)
                    }
                }
                if !r.alternatives.isEmpty {
                    HStack(spacing: 6) {
                        Text("Also weak:").font(.caption).foregroundStyle(.secondary)
                        ForEach(r.alternatives, id: \.self) { id in
                            if let m = Curriculum.shared.module(id) {
                                Button(m.title) { studying = m }.font(.caption).buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .sheet(item: $studying) { module in ExtraSessionSheet(module: module) }
    }
}

/// An unscheduled session: the module's notes, a timer, and a rating at the end.
struct ExtraSessionSheet: View {
    let module: StudyModule
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var started = Date()
    @State private var rating: Confidence?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ModuleContent(module: module)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("When you're done").font(.headline)
                            Spacer()
                            Text(started, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                        }
                        ConfidencePicker(selected: rating) { rating = $0 }
                        Button {
                            if let rating {
                                let minutes = max(5, Int(Date().timeIntervalSince(started) / 60))
                                PlanEngine.logExtra(moduleID: module.id, confidence: rating, minutes: minutes, context: context)
                            }
                            dismiss()
                        } label: { Text("Log session").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(rating == nil)
                    }
                    .card()
                }
                .pageColumn(680)
            }
            .background(Color.appBackground)
            .navigationTitle("Extra session")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }
}

// MARK: - Small views

struct WeekDayCell: View {
    let day: Date
    let milestones: [Milestone]

    private var color: Color {
        if milestones.contains(where: { $0.status == .completed }) { return .green }
        if milestones.contains(where: { $0.needsCheckIn() }) { return .orange }
        if let m = milestones.first(where: { $0.status == .planned }) { return SectionStyle.color(m.sectionID) }
        return Color.secondary.opacity(0.2)
    }

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        VStack(spacing: 6) {
            Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(.secondary)
            Text(day.formatted(.dateTime.day())).font(.headline)
            Circle().fill(color).frame(width: 7, height: 7)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(isToday ? Color.brand.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SectionConfidenceCard: View {
    let progress: [ModuleProgress]

    var body: some View {
        let averages = Recommender.sectionAverages(Dictionary(progress.map { ($0.moduleID, $0.confidence) }, uniquingKeysWith: { a, _ in a }))
        VStack(alignment: .leading, spacing: 12) {
            Text("Confidence by section").font(.headline)
            ForEach(Curriculum.shared.sections.filter { $0.weight > 0 }) { section in
                let avg = averages[section.id]
                HStack(spacing: 10) {
                    SectionBadge(sectionID: section.id, size: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(section.name).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(avg.map { String(format: "%.1f / 4", $0) } ?? "Not rated")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        ProgressView(value: avg ?? 0, total: 4).tint(avg.map(ConfidenceStyle.color(average:)) ?? .secondary)
                    }
                }
            }
        }
        .card()
    }
}

enum StudyStreak {
    /// Consecutive completed scheduled sessions, most recent first. A skip or a missed session ends the streak.
    static func count(_ milestones: [Milestone], now: Date = Date()) -> Int {
        let past = milestones.filter { !$0.isExtra && $0.status != .dropped && $0.date <= now }
            .sorted { $0.date > $1.date }
        var streak = 0
        for m in past {
            if m.status == .completed { streak += 1 }
            else if m.endDate > now { continue }
            else { break }
        }
        return streak
    }
}
