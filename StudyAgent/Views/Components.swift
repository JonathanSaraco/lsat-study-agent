import SwiftUI
import SwiftData

// MARK: - Milestone row

struct MilestoneRow: View {
    let milestone: Milestone
    var showsDay = false

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router

    private var subtitle: String {
        var parts = [milestone.date.shortTime, "\(milestone.durationMinutes) min", milestone.kind.title]
        if showsDay { parts.insert(milestone.date.relativeDayTitle, at: 0) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            SectionBadge(sectionID: milestone.sectionID, symbol: milestone.kind.symbol, size: 38)
                .opacity(milestone.status == .dropped ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(milestone.title)
                    .font(.headline)
                    .strikethrough(milestone.status == .dropped)
                    .lineLimit(2)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                if milestone.skipCount > 0 && milestone.status == .planned {
                    Label("Moved \(milestone.skipCount)×", systemImage: "arrow.uturn.forward")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            if milestone.status == .planned && !milestone.isExtra { actions }
            if milestone.status == .completed && !milestone.isExtra {
                Button("Mark as not studied", systemImage: "arrow.uturn.backward") {
                    PlanEngine.markNotStudied(milestone, context: context)
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if milestone.status == .planned && !milestone.isExtra {
                Button { router.skipMilestoneID = milestone.id } label: { Label("Skip", systemImage: "forward.fill") }
                    .tint(.orange)
                Button { studied() } label: { Label("Studied", systemImage: "checkmark") }
                    .tint(.green)
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch milestone.status {
        case .completed:
            if let level = milestone.confidenceLevel {
                Image(systemName: level.symbol).foregroundStyle(ConfidenceStyle.color(level.rawValue)).imageScale(.large)
            } else {
                Button("Rate") { router.ratingMilestoneID = milestone.id }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        case .dropped:
            Text("Trimmed").font(.caption).foregroundStyle(.secondary)
        case .planned:
            Menu { actions } label: { Image(systemName: "ellipsis.circle").imageScale(.large) }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Studied", systemImage: "checkmark.circle") { studied() }
        Button("Skip…", systemImage: "forward") { router.skipMilestoneID = milestone.id }
    }

    private func studied() {
        router.ratingMilestoneID = milestone.id
    }
}

// MARK: - Rate sheet

/// Confirms a session was studied and rates it. A planned session is only completed by Save or "Rate later",
/// so closing the sheet leaves it on the plan.
struct RateSheet: View {
    let milestone: Milestone
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Confidence?

    var body: some View {
        VStack(spacing: 22) {
            SectionBadge(sectionID: milestone.sectionID, symbol: milestone.kind.symbol, size: 56)
            VStack(spacing: 6) {
                Text("How confident do you feel?").font(.title2.bold())
                Text(milestone.title).font(.headline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            ConfidencePicker(selected: picked) { level in
                withAnimation(.snappy) { picked = level }
            }
            Group {
                if let picked, picked.rawValue <= Confidence.shaky.rawValue, AppPrefs.autoReview,
                   [.learn, .review, .practiceSet].contains(milestone.kind) {
                    Label("I'll add a review of this a few sessions from now.", systemImage: "arrow.triangle.2.circlepath")
                } else if picked != nil {
                    Label("This goes into your section confidence, which picks your extra study topics.", systemImage: "chart.bar")
                } else {
                    Text("Be honest. Low ratings bring the topic back for review.")
                }
            }
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)

            Button {
                if let picked {
                    PlanEngine.markStudied(milestone, context: context)   // no-op if already completed
                    PlanEngine.rate(milestone, confidence: picked, context: context)
                }
                dismiss()
            } label: {
                Text("Save").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(picked == nil)
            HStack(spacing: 24) {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if milestone.status == .planned {
                    Button("Mark studied, rate later") {
                        PlanEngine.markStudied(milestone, context: context)
                        dismiss()
                    }
                }
            }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: 520)
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Skip sheet

struct SkipSheet: View {
    let milestone: Milestone
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""

    private let quickReasons = ["Too tired", "Work or school", "Not feeling well", "Need a break", "Something came up"]

    private var preview: String {
        guard let settings = PlanSettings.load() else { return "" }
        let later = PlanEngine.planned(context).filter { $0.id != milestone.id && $0.date >= milestone.date }.count
        let next = PlanGenerator.slots(for: settings, after: max(milestone.date, Date())).first
        guard let next else { return "There are no study sessions left before your goal date, so this one will be trimmed." }
        return "\(milestone.title) moves to \(next.relativeDayTitle) at \(next.shortTime). "
            + (later > 0 ? "The \(later) session\(later == 1 ? "" : "s") after it each move one session later. " : "")
            + "If that runs past your goal date, the lowest-priority optional sessions get trimmed."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(preview, systemImage: "arrow.uturn.forward.circle")
                        .font(.callout)
                }
                Section("Why are you skipping? (optional)") {
                    FlowLayout {
                        ForEach(quickReasons, id: \.self) { quick in
                            Button(quick) { reason = quick }
                                .buttonStyle(.bordered)
                                .tint(reason == quick ? .orange : .secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    TextField("Or write your own", text: $reason, axis: .vertical)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Skip session")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") {
                        PlanEngine.skip(milestone, reason: reason, context: context)
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 380)
        #endif
    }
}

// MARK: - Milestone detail

struct MilestoneDetailView: View {
    let milestone: Milestone
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    SectionBadge(sectionID: milestone.sectionID, symbol: milestone.kind.symbol, size: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(milestone.title).font(.title2.bold())
                        Text("\(milestone.date.relativeDayTitle) · \(milestone.date.shortTime) · \(milestone.durationMinutes) min")
                            .foregroundStyle(.secondary)
                    }
                }
                if milestone.status == .planned && !milestone.isExtra {
                    HStack {
                        Button {
                            dismiss()
                            router.ratingMilestoneID = milestone.id
                        } label: { Label("Studied", systemImage: "checkmark").frame(maxWidth: .infinity).foregroundStyle(.white) }
                            .buttonStyle(.borderedProminent).tint(.green)
                        Button {
                            dismiss()
                            router.skipMilestoneID = milestone.id
                        } label: { Label("Skip", systemImage: "forward").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                }
                if milestone.status == .completed && !milestone.isExtra {
                    HStack {
                        Label("Studied", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Spacer()
                        Button("Mark as not studied", systemImage: "arrow.uturn.backward") {
                            PlanEngine.markNotStudied(milestone, context: context)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if milestone.kind == .review && milestone.modules.isEmpty {
                    Text("A targeted review. The app picks your weakest topic shortly before the session.")
                        .foregroundStyle(.secondary).card()
                }
                ForEach(milestone.modules) { module in
                    ModuleSummaryCard(module: module)
                }
            }
            .pageColumn(680)
        }
        .background(Color.appBackground)
        .navigationTitle(milestone.kind.title)
        .inlineTitle()
    }
}

struct ModuleSummaryCard: View {
    let module: StudyModule

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(module.title).font(.headline)
                Spacer()
                Pill(text: module.tier.title, color: SectionStyle.color(module.sectionID))
            }
            Text(module.summary).foregroundStyle(.secondary)
            if let resources = module.resources, !resources.isEmpty {
                Text("Learn it here").font(.subheadline.weight(.semibold))
                ResourceList(resources: resources)
                Divider()
            }
            Label(module.drill, systemImage: "figure.run").font(.callout)
            NavigationLink { ModuleDetailView(module: module) } label: {
                Label("Open in study guide", systemImage: "book")
            }
            .font(.callout.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
