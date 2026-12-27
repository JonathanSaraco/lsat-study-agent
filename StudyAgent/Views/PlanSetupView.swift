import SwiftUI
import SwiftData

/// First-run onboarding: welcome, then the plan setup.
struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var started = false

    var body: some View {
        if started {
            NavigationStack {
                PlanSetupView(isOnboarding: true, onDone: onFinish)
            }
        } else {
            welcome
        }
    }

    private var welcome: some View {
        ZStack {
            LinearGradient(colors: [.brand, .brandDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Spacer(minLength: 24)
                Image(systemName: "graduationcap.fill").font(.system(size: 56)).foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Learn anything,\nplanned backwards\nfrom your goal.")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Pick a subject, a goal date and how often you can study. I'll break it into focused sessions, put them on your calendar, and keep you on track.")
                        .font(.title3)
                        .opacity(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 12) {
                    feature("calendar.badge.clock", "A plan that fits your schedule, synced to Apple Calendar")
                    feature("bell.badge", "Reminders with Studied and Skip buttons. Skips move to your next session")
                    feature("chart.bar.xaxis", "Confidence tracking that brings weak topics back")
                    feature("bubble.left.and.text.bubble.right", "Optional AI tutor for the parts that don't click")
                }
                .foregroundStyle(.white)
                Spacer(minLength: 12)
                Button { withAnimation(.snappy) { started = true } } label: {
                    Text("Build my plan").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(.white, in: Capsule()).foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
            }
            .padding(32)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func feature(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol).frame(width: 26) }
    }
}

/// Creates or edits the plan. Shows a live preview of the sessions available and how deep the plan can go.
struct PlanSetupView: View {
    var isOnboarding = false
    var onDone: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var settings = PlanSettings.load() ?? .default
    @State private var connectCalendar = AppPrefs.calendarSync
    @State private var enableReminders = true
    @State private var customDate = false
    @State private var confirmRebuild = false

    @State private var curriculum = Curriculum.shared
    private var goalDates: [GoalDate] { curriculum.goal.dates ?? [] }

    private var preview: PlanPreview {
        let covered = Set(PlanEngine.progress(context).filter { $0.confidence >= Confidence.solid.rawValue }.map(\.moduleID))
        return PlanGenerator.preview(for: settings, covered: covered)
    }

    var body: some View {
        Form {
            if isOnboarding { subjectSection }
            goalDateSection
            scheduleSection
            previewSection
            if isOnboarding { connectSection }
        }
        .formStyle(.grouped)
        .navigationTitle(isOnboarding ? "Build your plan" : "Edit plan")
        .toolbar {
            if !isOnboarding {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isOnboarding ? "Create plan" : "Rebuild plan") {
                    if isOnboarding { create() } else { confirmRebuild = true }
                }
                .disabled(preview.sessionCount == 0)
            }
        }
        .confirmationDialog("Rebuild your plan?", isPresented: $confirmRebuild, titleVisibility: .visible) {
            Button("Rebuild") { create() }
        } message: {
            Text("Upcoming sessions are replaced. Completed sessions, ratings and skips are kept, and topics you've rated Solid or better aren't scheduled again.")
        }
        .onAppear { customDate = !goalDates.contains(where: isGoalDate) }
    }

    // MARK: Sections

    /// Only during onboarding, when there is no plan to lose. Later, Settings switches subjects and resets the plan.
    private var subjectSection: some View {
        let choices = Curriculum.choices
        return Section {
            Picker("Subject", selection: Binding(
                get: { Curriculum.selectedID },
                set: { id in
                    guard let choice = choices.first(where: { $0.id == id }) else { return }
                    Curriculum.select(choice)
                    curriculum = choice.curriculum
                    settings.goalDate = PlanSettings.default.goalDate
                    settings.startDate = min(settings.startDate, settings.goalDate)
                    customDate = !goalDates.contains(where: isGoalDate)
                })) {
                ForEach(choices) { Text($0.curriculum.name).tag($0.id) }
            }
        } header: {
            Text("What do you want to study?")
        } footer: {
            Text(curriculum.summary)
        }
    }

    private var goalDateSection: some View {
        Section {
            let upcoming = goalDates.filter { ($0.value ?? .distantPast) > Date() }
            if !upcoming.isEmpty {
                Picker("Date", selection: Binding(
                    get: { customDate ? "custom" : (upcoming.first { isGoalDate($0) }?.id ?? "custom") },
                    set: { id in
                        if id == "custom" { customDate = true }
                        else if let d = upcoming.first(where: { $0.id == id })?.value { customDate = false; settings.goalDate = d }
                    })) {
                    ForEach(upcoming) { Text($0.label).tag($0.id) }
                    Text("Other date…").tag("custom")
                }
            }
            if customDate || upcoming.isEmpty {
                DatePicker("Goal date", selection: $settings.goalDate, in: Date()..., displayedComponents: .date)
            }
            DatePicker("Start studying", selection: $settings.startDate, in: Calendar.current.startOfDay(for: Date())...settings.goalDate,
                       displayedComponents: .date)
            if !isOnboarding { LabeledContent("Studying", value: curriculum.name) }
        } header: {
            Text("When do you want to be ready?")
        } footer: {
            Text(goalDates.first { isGoalDate($0) }?.note ?? curriculum.goal.dateNote ?? "The plan works back from this date.")
        }
    }

    private func isGoalDate(_ date: GoalDate) -> Bool {
        date.value.map { Calendar.current.isDate($0, inSameDayAs: settings.goalDate) } ?? false
    }

    private var scheduleSection: some View {
        Section {
            Picker("How often", selection: $settings.frequency) {
                ForEach(StudyFrequency.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: settings.frequency) { _, f in if f != .custom { settings.weekdays = f.defaultWeekdays } }
            WeekdayPicker(weekdays: Binding(get: { settings.weekdays }, set: { settings.weekdays = $0; settings.frequency = matchFrequency($0) }))
            DatePicker("Start time", selection: timeBinding, displayedComponents: .hourAndMinute)
            Picker("Session length", selection: $settings.sessionMinutes) {
                ForEach([30, 45, 60, 75, 90, 120, 150, 180], id: \.self) { m in
                    Text(m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60) min").tag(m)
                }
            }
        } header: {
            Text("Your study rhythm")
        } footer: {
            Text("Checkpoints and projects can run longer than the length you pick.")
        }
    }

    private var previewSection: some View {
        let p = preview
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    stat("\(p.sessionCount)", "sessions")
                    stat(String(format: "%.0f", p.totalHours), "hours")
                    stat("\(p.checkpoints)", "checkpoints")
                    stat("\(weeks)", "weeks")
                }
                HStack {
                    Pill(text: p.depth.title + " depth", color: depthColor(p.depth), symbol: "square.stack.3d.up.fill")
                    Spacer()
                    Text("\(p.coveredModules) of \(p.totalModules) topics").font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(p.coveredModules), total: Double(max(p.totalModules, 1)))
                    .tint(depthColor(p.depth))
                Text(p.depth.detail).font(.callout).foregroundStyle(.secondary)
                PhaseBar(items: p.items)
            }
            .padding(.vertical, 6)
        } header: {
            Text("Your plan")
        } footer: {
            if p.sessionCount == 0 { Text("No study days fall between your start date and goal date. Add days or move the dates.") }
        }
    }

    private var connectSection: some View {
        Section {
            Toggle(isOn: $enableReminders) {
                Label("Remind me and follow up", systemImage: "bell.badge")
            }
            Toggle(isOn: $connectCalendar) {
                Label("Add sessions to Apple Calendar", systemImage: "calendar.badge.plus")
            }
        } header: {
            Text("Stay on track")
        } footer: {
            Text("Calendar sessions go in their own \"Study Agent\" calendar, which syncs to your other devices through iCloud.")
        }
    }

    // MARK: Helpers

    private var weeks: Int {
        max(1, Int(ceil(settings.goalDate.timeIntervalSince(max(settings.startDate, Date())) / (7 * 86_400))))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).bold()).contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func depthColor(_ d: PlanDepth) -> Color {
        switch d {
        case .condensed: .orange
        case .core: .yellow
        case .standard: .mint
        case .comprehensive: .green
        case .mastery: .brand
        }
    }

    private func matchFrequency(_ days: Set<Int>) -> StudyFrequency {
        StudyFrequency.allCases.first { $0 != .custom && $0.defaultWeekdays == days } ?? .custom
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: settings.startMinutes / 60, minute: settings.startMinutes % 60, second: 0, of: Date()) ?? Date() },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); settings.startMinutes = (c.hour ?? 19) * 60 + (c.minute ?? 0) }
        )
    }

    private func create() {
        let snapshot = settings
        Task { @MainActor in
            if isOnboarding {
                if enableReminders {
                    let granted = await NotificationManager.shared.requestAuthorization()
                    UserDefaults.standard.set(granted, forKey: PrefKey.remindersEnabled)
                }
                if connectCalendar {
                    let granted = await CalendarSync.shared.requestAccess()
                    UserDefaults.standard.set(granted, forKey: PrefKey.calendarSync)
                }
            }
            PlanEngine.createPlan(snapshot, context: context)
            onDone()
            if !isOnboarding { dismiss() }
        }
    }
}

/// A coloured bar showing the plan's phases.
struct PhaseBar: View {
    let items: [PlanItem]

    private var groups: [(String, Int, Color)] {
        let learn = items.filter { $0.kind == .learn }.count
        let practice = items.filter { [.practiceSet, .review].contains($0.kind) }.count
        let tests = items.filter { [.checkpoint, .checkpointReview, .baseline].contains($0.kind) }.count
        let other = items.filter { [.project, .wrapUp].contains($0.kind) }.count
        return [("Learn", learn, SectionStyle.palette[0]), ("Drill & review", practice, SectionStyle.palette[1]),
                ("Checkpoints", tests, SectionStyle.palette[3]), ("Projects & wrap-up", other, SectionStyle.palette[2])]
            .filter { $0.1 > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(groups, id: \.0) { g in
                        RoundedRectangle(cornerRadius: 4).fill(g.2)
                            .frame(width: max(6, (geo.size.width - CGFloat(groups.count - 1) * 3) * CGFloat(g.1) / CGFloat(max(items.count, 1))))
                    }
                }
            }
            .frame(height: 10)
            FlowLayout(spacing: 12) {
                ForEach(groups, id: \.0) { g in
                    HStack(spacing: 5) {
                        Circle().fill(g.2).frame(width: 8, height: 8)
                        Text("\(g.0) \(g.1)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct WeekdayPicker: View {
    @Binding var weekdays: Set<Int>

    private var ordered: [Int] {
        let first = Calendar.current.firstWeekday - 1
        return (0..<7).map { (first + $0) % 7 + 1 }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ordered, id: \.self) { day in
                let on = weekdays.contains(day)
                Button {
                    if on { if weekdays.count > 1 { weekdays.remove(day) } } else { weekdays.insert(day) }
                } label: {
                    Text(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(on ? .white : .primary)
                        .background(on ? Color.brand : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }
}
