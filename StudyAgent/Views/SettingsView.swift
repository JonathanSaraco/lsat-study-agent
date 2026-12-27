import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(PrefKey.remindersEnabled) private var remindersEnabled = false
    @AppStorage(PrefKey.leadMinutes) private var leadMinutes = 15
    @AppStorage(PrefKey.nudgesEnabled) private var nudgesEnabled = true
    @AppStorage(PrefKey.weeklyBriefing) private var weeklyBriefing = true
    @AppStorage(PrefKey.calendarSync) private var calendarSync = false
    @AppStorage(PrefKey.calendarAlerts) private var calendarAlerts = false
    @AppStorage(PrefKey.autoReview) private var autoReview = true
    @AppStorage(AIKey.enabled) private var aiEnabled = false
    @AppStorage("hasOnboarded") private var hasOnboarded = true

    @State private var editingPlan = false
    @State private var alert: String?
    @State private var confirmRemoveCalendar = false
    @State private var confirmReset = false
    @State private var importing = false
    @State private var switchingTo: Curriculum.Choice?

    var body: some View {
        Form {
            Section("Plan") {
                if let s = PlanSettings.load() {
                    LabeledContent("Goal date", value: s.goalDate.formatted(date: .long, time: .omitted))
                    LabeledContent("Rhythm", value: "\(s.frequency.title) · \(s.sessionMinutes) min")
                }
                Button { editingPlan = true } label: { Label("Edit plan…", systemImage: "slider.horizontal.3") }
                Toggle(isOn: $autoReview) { Label("Bring back shaky topics for review", systemImage: "arrow.triangle.2.circlepath") }
            }

            Section {
                Toggle(isOn: $remindersEnabled) { Label("Study reminders", systemImage: "bell.badge") }
                Picker(selection: $leadMinutes) {
                    Text("At start time").tag(0)
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) min before").tag($0) }
                } label: { Label("Remind me", systemImage: "alarm") }
                    .disabled(!remindersEnabled)
                Toggle(isOn: $nudgesEnabled) { Label("Follow up if I don't report", systemImage: "hand.wave") }
                    .disabled(!remindersEnabled)
                Toggle(isOn: $weeklyBriefing) { Label("Sunday evening briefing", systemImage: "newspaper") }
                    .disabled(!remindersEnabled)
                Button { Task { await NotificationManager.shared.sendTest(context) } } label: {
                    Label("Send a test reminder", systemImage: "paperplane")
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("Reminders have Studied and Skip buttons. If a session ends without a report, you get a nudge 30 minutes later and a last call the next morning. The test reminder uses your real next session.")
            }

            Section {
                Toggle(isOn: $calendarSync) { Label("Sync to Apple Calendar", systemImage: "calendar.badge.plus") }
                Toggle(isOn: $calendarAlerts) { Label("Calendar alerts too", systemImage: "bell") }
                    .disabled(!calendarSync)
                if calendarSync, let err = CalendarSync.shared.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
                Button(role: .destructive) { confirmRemoveCalendar = true } label: {
                    Label("Remove Study Agent calendar", systemImage: "calendar.badge.minus")
                }
            } header: {
                Text("Calendar")
            } footer: {
                Text("Sessions go in a separate \"Study Agent\" calendar and update whenever the plan changes. Leave calendar alerts off to avoid getting two reminders.")
            }

            Section {
                NavigationLink { AISettingsView() } label: {
                    LabeledContent { Text(aiEnabled ? "On" : "Off") } label: { Label("AI tutor and advisor", systemImage: "sparkles") }
                }
            } footer: {
                Text("Optional. Everything else works without it, at no cost.")
            }

            Section {
                let choices = Curriculum.choices
                Picker("Studying", selection: Binding(
                    get: { Curriculum.selectedID },
                    set: { id in if id != Curriculum.selectedID { switchingTo = choices.first { $0.id == id } } })) {
                    ForEach(choices) { Text($0.curriculum.name).tag($0.id) }
                }
                LabeledContent("Version", value: "v\(Curriculum.shared.version) · reviewed \(Curriculum.shared.lastReviewed)")
                Button { importing = true } label: { Label("Import a curriculum…", systemImage: "square.and.arrow.down") }
            } header: {
                Text("Curriculum")
            } footer: {
                Text("Pick a subject, or study any other by importing a curriculum file (JSON). Switching starts a new plan.")
            }

            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Button("Reset everything…", role: .destructive) { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .sheet(isPresented: $editingPlan) {
            NavigationStack { PlanSetupView() }
            #if os(macOS)
                .frame(minWidth: 560, minHeight: 680)
            #endif
        }
        .onChange(of: remindersEnabled) { _, on in
            Task {
                if on, !(await NotificationManager.shared.requestAuthorization()) {
                    remindersEnabled = false
                    alert = "Notifications are turned off for Study Agent. Allow them in System Settings, then try again."
                }
                await PlanCoordinator.refresh(context)
            }
        }
        .onChange(of: calendarSync) { _, on in
            Task {
                if on, !(await CalendarSync.shared.requestAccess()) {
                    calendarSync = false
                    alert = "Calendar access is off. Allow full calendar access for Study Agent in System Settings > Privacy."
                }
                await PlanCoordinator.refresh(context)
            }
        }
        .onChange(of: leadMinutes) { _, _ in PlanCoordinator.changed(context) }
        .onChange(of: nudgesEnabled) { _, _ in PlanCoordinator.changed(context) }
        .onChange(of: weeklyBriefing) { _, _ in PlanCoordinator.changed(context) }
        .onChange(of: calendarAlerts) { _, _ in PlanCoordinator.changed(context) }
        .alert("Permission needed", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(alert ?? "") }
        .confirmationDialog("Remove the Study Agent calendar?", isPresented: $confirmRemoveCalendar, titleVisibility: .visible) {
            Button("Remove calendar", role: .destructive) {
                calendarSync = false
                CalendarSync.shared.removeStudyCalendar(context)
            }
        } message: { Text("This deletes the calendar and all its events from every device. Your plan in the app is not affected.") }
        .modifier(CurriculumSwitcher(importing: $importing, switchingTo: $switchingTo, onSwitched: reset))
        .confirmationDialog("Reset everything?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Delete plan, history and tutor chats", role: .destructive) { reset() }
        } message: { Text("This can't be undone. API keys stay in your Keychain.") }
    }

    private func reset() {
        try? context.delete(model: Milestone.self)
        try? context.delete(model: SkipRecord.self)
        try? context.delete(model: ModuleProgress.self)
        try? context.delete(model: TutorThread.self)
        try? context.save()
        PlanSettings.clear()
        PlanCoordinator.changed(context)
        hasOnboarded = false
    }
}

/// Picks, checks and confirms a new curriculum. The plan is only reset once the new file is in place.
private struct CurriculumSwitcher: ViewModifier {
    @Binding var importing: Bool
    @Binding var switchingTo: Curriculum.Choice?
    var onSwitched: () -> Void
    @State private var pending: Curriculum?
    @State private var error: String?

    private var pendingShown: Binding<Bool> { Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }) }
    private var switchShown: Binding<Bool> { Binding(get: { switchingTo != nil }, set: { if !$0 { switchingTo = nil } }) }
    private var errorShown: Binding<Bool> { Binding(get: { error != nil }, set: { if !$0 { error = nil } }) }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do { pending = try Curriculum.read(from: result.get()) } catch { self.error = error.localizedDescription }
            }
            .alert("Couldn't use that file", isPresented: errorShown) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .confirmationDialog("Switch to \(pending?.name ?? "this curriculum")?", isPresented: pendingShown,
                                titleVisibility: .visible, presenting: pending) { curriculum in
                Button("Switch and start a new plan", role: .destructive) { change { try Curriculum.install(curriculum) } }
            } message: { _ in Text("This deletes your current plan, history and tutor chats.") }
            .confirmationDialog("Switch to \(switchingTo?.curriculum.name ?? "this curriculum")?", isPresented: switchShown,
                                titleVisibility: .visible, presenting: switchingTo) { choice in
                Button("Switch and start a new plan", role: .destructive) { change { Curriculum.select(choice) } }
            } message: { _ in Text("This deletes your current plan, history and tutor chats.") }
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            onSwitched()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AISettingsView: View {
    @AppStorage(AIKey.enabled) private var enabled = false
    @AppStorage(AIKey.provider) private var provider = "anthropic"
    @AppStorage(AIKey.anthropicModel) private var anthropicModel = AnthropicProvider.defaultModel
    @AppStorage(AIKey.anthropicEffort) private var effort = "medium"
    @AppStorage(AIKey.compatPreset) private var presetID = "ollama"
    @AppStorage(AIKey.compatBaseURL) private var baseURL = OpenAICompatibleProvider.presets[0].baseURL
    @AppStorage(AIKey.compatModel) private var compatModel = OpenAICompatibleProvider.presets[0].model
    @AppStorage(AIKey.monthlyTokenCap) private var cap = 1_000_000
    @AppStorage(AIKey.advisorUsesAI) private var advisorUsesAI = false

    @State private var anthropicKey = KeychainStore.get("anthropic")
    @State private var compatKey = ""
    @State private var testResult: String?
    @State private var testing = false

    private var preset: OpenAICompatibleProvider.Preset {
        OpenAICompatibleProvider.presets.first { $0.id == presetID } ?? OpenAICompatibleProvider.presets[0]
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) { Label("Use AI", systemImage: "sparkles") }
            } footer: {
                Text("Off by default. When on, the app calls a model only when you ask: a Tutor question, a follow-up, or \"Ask AI\" for a study suggestion. Planning, reminders and recommendations never use tokens.")
            }

            Section("Provider") {
                Picker("Provider", selection: $provider) {
                    Text("Claude (Anthropic)").tag("anthropic")
                    Text("OpenAI-compatible").tag("openai-compatible")
                }
                .pickerStyle(.segmented)
            }
            .disabled(!enabled)

            if provider == "anthropic" { anthropicSection } else { compatSection }

            Section {
                Picker("Monthly limit", selection: $cap) {
                    Text("250K tokens").tag(250_000)
                    Text("1M tokens").tag(1_000_000)
                    Text("5M tokens").tag(5_000_000)
                    Text("No limit").tag(0)
                }
                let month = UsageLedger.current()
                LabeledContent("Used this month", value: "\(month.usage.total.formatted(.number.notation(.compactName))) tokens · \(month.requests) requests")
                if month.estimatedUSD > 0 {
                    LabeledContent("Estimated Claude cost") {
                        Text(month.estimatedUSD, format: .currency(code: "USD").precision(.fractionLength(2)))
                    }
                }
            } header: {
                Text("Spending guardrail")
            } footer: {
                Text("A typical Tutor question with a follow-up uses about 3-8K tokens. On Claude Haiku 5.5 that's a fraction of a cent; on Opus 5.6, a few cents. The app stops calling the model when you hit the limit.")
            }
            .disabled(!enabled)

            Section {
                Toggle("Offer AI study suggestions", isOn: $advisorUsesAI)
                Button {
                    testing = true
                    Task { testResult = await AIService.testConnection(); testing = false }
                } label: {
                    HStack {
                        Label("Test connection", systemImage: "antenna.radiowaves.left.and.right")
                        if testing { Spacer(); ProgressView().controlSize(.small) }
                    }
                }
                .disabled(testing)
                if let testResult { Text(testResult).font(.callout).foregroundStyle(.secondary) }
            }
            .disabled(!enabled)
        }
        .formStyle(.grouped)
        .navigationTitle("AI")
        .onAppear { compatKey = KeychainStore.get("openai-compatible.\(presetID)") }
        .onChange(of: presetID) { _, id in
            if let p = OpenAICompatibleProvider.presets.first(where: { $0.id == id }) {
                baseURL = p.baseURL
                compatModel = p.model
            }
            compatKey = KeychainStore.get("openai-compatible.\(id)")
        }
    }

    private var anthropicSection: some View {
        Section {
            SecureField("API key (sk-ant-…)", text: $anthropicKey)
                .onChange(of: anthropicKey) { _, v in KeychainStore.set(v.trimmingCharacters(in: .whitespacesAndNewlines), for: "anthropic") }
            Picker("Model", selection: $anthropicModel) {
                ForEach(AnthropicProvider.models) { m in
                    Text("\(m.name) · $\(m.inputPerMTok, specifier: "%g")/$\(m.outputPerMTok, specifier: "%g")").tag(m.id)
                }
            }
            if let m = AnthropicProvider.models.first(where: { $0.id == anthropicModel }) {
                Text(m.note).font(.caption).foregroundStyle(.secondary)
            }
            Picker("Thinking effort", selection: $effort) {
                ForEach(AnthropicProvider.efforts, id: \.self) { Text($0.capitalized).tag($0) }
            }
        } header: {
            Text("Claude")
        } footer: {
            Text("Prices are per million input/output tokens. A Claude.ai Pro or Max subscription doesn't include API access: create a key at platform.claude.com (Console > API Keys) and add prepaid credit. Your key is stored in the Keychain on this device.")
        }
        .disabled(!enabled)
    }

    private var compatSection: some View {
        Section {
            Picker("Service", selection: $presetID) {
                ForEach(OpenAICompatibleProvider.presets) { Text($0.name).tag($0.id) }
            }
            TextField("Base URL", text: $baseURL)
                #if os(iOS)
                .keyboardType(.URL).textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            TextField("Model", text: $compatModel)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            if preset.needsKey {
                SecureField("API key", text: $compatKey)
                    .onChange(of: compatKey) { _, v in KeychainStore.set(v.trimmingCharacters(in: .whitespacesAndNewlines), for: "openai-compatible.\(presetID)") }
            }
        } header: {
            Text("OpenAI-compatible")
        } footer: {
            Text(preset.note)
        }
        .disabled(!enabled)
    }
}
