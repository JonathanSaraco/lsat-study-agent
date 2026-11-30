import SwiftUI

private struct RequestSkipKey: EnvironmentKey {
    static let defaultValue: (StudySession) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Asks the root view to present the "Skip study" sheet for a session.
    var requestSkip: (StudySession) -> Void {
        get { self[RequestSkipKey.self] }
        set { self[RequestSkipKey.self] = newValue }
    }
}

struct SessionRow: View {
    let session: StudySession
    var showsDay = false

    @Environment(\.modelContext) private var context
    @Environment(\.requestSkip) private var requestSkip

    private var subtitle: String {
        let time = session.date.formatted(date: .omitted, time: .shortened)
        let base = "\(time) · \(session.durationMinutes) min"
        return showsDay ? "\(session.date.relativeDayTitle) · \(base)" : base
    }

    var body: some View {
        HStack(spacing: 12) {
            TopicBadge(topic: session.topic)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.topic.title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                if session.status == .skipped, let reason = session.skipReason {
                    Text("Skipped: \(reason)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            if session.status == .planned { actions }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if session.status == .planned {
                Button { requestSkip(session) } label: { Label("Skip", systemImage: "forward.fill") }
                    .tint(.orange)
                Button { complete() } label: { Label("Done", systemImage: "checkmark") }
                    .tint(.green)
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch session.status {
        case .completed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.large)
        case .skipped:
            Image(systemName: "minus.circle.fill").foregroundStyle(.orange).imageScale(.large)
        case .planned:
            Menu { actions } label: {
                Image(systemName: "ellipsis.circle").imageScale(.large)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Mark done", systemImage: "checkmark") { complete() }
        Button("Skip…", systemImage: "forward.fill") { requestSkip(session) }
    }

    private func complete() {
        ScheduleEngine.markCompleted(session, context: context)
    }
}
