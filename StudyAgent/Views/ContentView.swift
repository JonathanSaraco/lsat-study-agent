import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @Query(sort: \Milestone.date) private var milestones: [Milestone]
    @State private var showCheckIn = false

    var body: some View {
        @Bindable var router = router
        Group {
            if hasOnboarded {
                platformRoot
            } else {
                OnboardingView { hasOnboarded = true }
            }
        }
        .sheet(item: sheetBinding(\.ratingMilestoneID)) { m in RateSheet(milestone: m) }
        .sheet(item: sheetBinding(\.skipMilestoneID)) { m in SkipSheet(milestone: m) }
        .sheet(item: sheetBinding(\.focusedMilestoneID)) { m in
            NavigationStack {
                MilestoneDetailView(milestone: m)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { router.focusedMilestoneID = nil } } }
            }
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 520)
            #endif
        }
        .sheet(isPresented: $showCheckIn) { CheckInSheet() }
        .onOpenURL { router.handle(url: $0) }
        .task {
            #if DEBUG
            seedDemoIfRequested()
            #endif
            await PlanCoordinator.refresh(context)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, hasOnboarded else { return }
            Task {
                await PlanCoordinator.refresh(context)
                var suppress = false
                #if DEBUG
                suppress = ProcessInfo.processInfo.arguments.contains("-tab")
                #endif
                if !suppress && !PlanEngine.overdue(context).isEmpty && router.ratingMilestoneID == nil { showCheckIn = true }
            }
        }
    }

    #if DEBUG
    /// Launch arguments for screenshots and manual testing: `-seedDemo` builds a plan with sample history,
    /// `-tab <name>` opens a tab.
    private func seedDemoIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let tab = AppRouter.Tab(rawValue: args[i + 1]) {
            router.tab = tab
        }
        guard args.contains("-seedDemo"), PlanEngine.milestones(context).isEmpty else { return }
        let cal = Calendar.current
        var settings = PlanSettings.default
        settings.startDate = cal.date(byAdding: .day, value: -10, to: cal.startOfDay(for: Date()))!
        PlanEngine.createPlan(settings, context: context, now: settings.startDate)
        let past = PlanEngine.planned(context).filter { $0.date < Date() }
        for (i, m) in past.enumerated() where i < past.count - 1 {
            PlanEngine.markStudied(m, context: context, at: m.endDate)
            PlanEngine.rate(m, confidence: Confidence(rawValue: [3, 2, 4, 1, 3, 2][i % 6])!, context: context)
        }
        hasOnboarded = true
    }
    #endif

    private func sheetBinding(_ keyPath: ReferenceWritableKeyPath<AppRouter, UUID?>) -> Binding<Milestone?> {
        Binding(
            get: { router[keyPath: keyPath].flatMap { id in milestones.first { $0.id == id } } },
            set: { router[keyPath: keyPath] = $0?.id }
        )
    }

    @ViewBuilder private var platformRoot: some View {
        @Bindable var router = router
        #if os(iOS)
        TabView(selection: $router.tab) {
            ForEach([AppRouter.Tab.today, .plan, .guide, .tutor, .progress]) { tab in
                destination(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        #else
        NavigationSplitView {
            List(selection: Binding(get: { router.tab }, set: { if let t = $0 { router.tab = t } })) {
                Section {
                    ForEach([AppRouter.Tab.today, .plan, .guide, .tutor, .progress]) { tab in
                        Label(tab.title, systemImage: tab.symbol).tag(tab)
                    }
                }
                Section { Label(AppRouter.Tab.settings.title, systemImage: AppRouter.Tab.settings.symbol).tag(AppRouter.Tab.settings) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            destination(router.tab)
        }
        .frame(minWidth: 960, minHeight: 660)
        #endif
    }

    @ViewBuilder private func destination(_ tab: AppRouter.Tab) -> some View {
        switch tab {
        case .today: TodayView()
        case .plan: PlanView()
        case .guide: GuideView()
        case .tutor: TutorView()
        case .progress: InsightsView()
        case .settings: NavigationStack { SettingsView() }
        }
    }
}

/// Shown when the app opens and past sessions haven't been reported.
struct CheckInSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Milestone] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { m in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                SectionBadge(sectionID: m.sectionID, symbol: m.kind.symbol, size: 34)
                                VStack(alignment: .leading) {
                                    Text(m.title).font(.headline)
                                    Text(status(m)).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            if m.status == .planned && m.needsCheckIn() {
                                HStack {
                                    Button {
                                        withAnimation { PlanEngine.markStudied(m, context: context) }
                                    } label: { Label("Studied", systemImage: "checkmark").frame(maxWidth: .infinity).foregroundStyle(.white) }
                                        .buttonStyle(.borderedProminent).tint(.green)
                                    Button {
                                        withAnimation { PlanEngine.skip(m, reason: "Missed", context: context) }
                                    } label: { Label("Skipped", systemImage: "forward").frame(maxWidth: .infinity) }
                                        .buttonStyle(.bordered)
                                }
                            } else if m.status == .completed && m.confidence == nil {
                                Text("How confident do you feel?").font(.subheadline.weight(.semibold))
                                ConfidencePicker(selected: nil) { level in
                                    withAnimation { PlanEngine.rate(m, confidence: level, context: context) }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                } footer: {
                    Text("Skipped sessions move to your next study slot and everything after shifts by one.")
                }
            }
            .navigationTitle("Catch up")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { if items.isEmpty { items = PlanEngine.overdue(context) } }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }

    private func status(_ m: Milestone) -> String {
        switch m.status {
        case .completed: m.confidenceLevel.map { "Done · \($0.title)" } ?? "Done"
        case .dropped: "Trimmed to fit before your goal date"
        case .planned: m.needsCheckIn() ? "\(m.date.relativeDayTitle) · \(m.date.shortTime)"
            : "Moved to \(m.date.relativeDayTitle) · \(m.date.shortTime)"
        }
    }
}
