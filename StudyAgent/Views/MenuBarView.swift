#if os(macOS)
import SwiftUI
import SwiftData

/// Menu bar extra on the Mac: always one click from your next session, with Studied, Skip and a rating.
struct MenuBarView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow
    @Query(sort: \Milestone.date) private var milestones: [Milestone]
    @State private var rating: Milestone?

    private var planned: [Milestone] { milestones.filter { $0.status == .planned && !$0.isExtra } }
    private var overdue: [Milestone] { planned.filter { $0.needsCheckIn() } }
    private var next: Milestone? { planned.first { $0.endDate >= Date() } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let m = rating {
                Text("How confident do you feel?").font(.headline)
                Text(m.title).font(.subheadline).foregroundStyle(.secondary)
                ConfidencePicker(selected: nil) { level in
                    PlanEngine.markStudied(m, context: context)
                    PlanEngine.rate(m, confidence: level, context: context)
                    rating = nil
                }
                HStack {
                    Button("Cancel") { rating = nil }
                    Spacer()
                    Button("Mark studied, rate later") {
                        PlanEngine.markStudied(m, context: context)
                        rating = nil
                    }
                }
                .buttonStyle(.borderless)
            } else {
                if let m = overdue.first {
                    card(m, label: "Did you study this?")
                } else if let m = next {
                    card(m, label: Calendar.current.isDateInToday(m.date) ? "Today" : "Up next")
                } else {
                    Text("No sessions planned.").foregroundStyle(.secondary)
                }
                if let rec = Recommender.recommend(PlanEngine.snapshot(context)), let module = rec.module {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Extra study pick").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(module.title).font(.subheadline.weight(.medium))
                    }
                }
            }
            Divider()
            Button("Open Study Agent") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 340)
    }

    private func card(_ m: Milestone, label: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.caption.weight(.bold)).textCase(.uppercase).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                SectionBadge(sectionID: m.sectionID, symbol: m.kind.symbol, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.title).font(.headline).lineLimit(2)
                    Text("\(m.date.relativeDayTitle) · \(m.date.shortTime) · \(m.durationMinutes) min")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button {
                    rating = m
                } label: { Label("Studied", systemImage: "checkmark").frame(maxWidth: .infinity).foregroundStyle(.white) }
                    .buttonStyle(.borderedProminent).tint(.green)
                Button { PlanEngine.skip(m, reason: "Skipped from the menu bar", context: context) } label: {
                    Label("Skip", systemImage: "forward").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
#endif
