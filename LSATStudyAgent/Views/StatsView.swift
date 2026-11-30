import SwiftUI
import SwiftData

struct StatsView: View {
    @Query(sort: \StudySession.date) private var sessions: [StudySession]

    private var completed: [StudySession] { sessions.filter { $0.status == .completed } }
    private var skipped: [StudySession] { sessions.filter { $0.status == .skipped } }

    private var completionRate: String {
        let total = completed.count + skipped.count
        guard total > 0 else { return "—" }
        return "\(Int((Double(completed.count) / Double(total) * 100).rounded()))%"
    }

    private var recentSkips: [StudySession] {
        Array(skipped.sorted { ($0.skippedAt ?? $0.date) > ($1.skippedAt ?? $1.date) }.prefix(8))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StatCard(title: "Completed", value: "\(completed.count)", symbol: "checkmark.circle.fill", color: .green)
                        StatCard(title: "Skipped", value: "\(skipped.count)", symbol: "minus.circle.fill", color: .orange)
                        StatCard(title: "Streak", value: "\(StudyStats.streak(sessions))", symbol: "flame.fill", color: .red)
                        StatCard(title: "Follow-through", value: completionRate, symbol: "target", color: .accentColor)
                    }
                    topicCard
                    skipLog
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color.appBackground)
            .navigationTitle("Progress")
        }
    }

    private var topicCard: some View {
        let counts = Dictionary(grouping: completed, by: { $0.topic }).mapValues { $0.count }
        let maxCount = max(counts.values.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Completed by topic").font(.headline)
            ForEach(StudyTopic.allCases, id: \.self) { topic in
                let count = counts[topic] ?? 0
                VStack(spacing: 6) {
                    HStack {
                        TopicBadge(topic: topic, size: 28)
                        Text(topic.title)
                        Spacer()
                        Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    ProgressView(value: Double(count), total: Double(maxCount))
                        .tint(topic.color)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var skipLog: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent skips").font(.headline)
            if recentSkips.isEmpty {
                Text("No skipped sessions yet.").foregroundStyle(.secondary)
            } else {
                ForEach(recentSkips, id: \.id) { session in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.skipReason ?? "No reason given")
                        Text("\(session.topic.title) · \(session.date.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if session.id != recentSkips.last?.id { Divider() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color).imageScale(.large)
            Text(value).font(.system(.title, design: .rounded).bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

#Preview {
    StatsView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
