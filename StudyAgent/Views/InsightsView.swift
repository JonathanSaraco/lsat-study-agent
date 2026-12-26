import Charts
import SwiftUI
import SwiftData

struct InsightsView: View {
    @Query(sort: \Milestone.date) private var milestones: [Milestone]
    @Query private var progress: [ModuleProgress]
    @Query(sort: \SkipRecord.skippedAt, order: .reverse) private var skips: [SkipRecord]
    @AppStorage(AIKey.enabled) private var aiEnabled = false

    private var completed: [Milestone] { milestones.filter { $0.status == .completed } }
    private var ratings: [String: Int] { Dictionary(progress.map { ($0.moduleID, $0.confidence) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StatCard(title: "Sessions done", value: "\(completed.count)", symbol: "checkmark.circle.fill", color: .green)
                        StatCard(title: "Hours studied", value: String(format: "%.0f", Double(completed.map(\.durationMinutes).reduce(0, +)) / 60),
                                 symbol: "clock.fill", color: .brand)
                        StatCard(title: "Skips", value: "\(skips.count)", symbol: "forward.fill", color: .orange)
                        StatCard(title: "Streak", value: "\(StudyStreak.count(milestones))", symbol: "flame.fill", color: .red)
                    }
                    weeklyChart
                    if !progress.isEmpty { SectionConfidenceCard(progress: progress) }
                    topicGrid
                    skipLog
                    if aiEnabled { usageCard }
                }
                .pageColumn(820)
            }
            .background(Color.appBackground)
            .navigationTitle("Progress")
        }
    }

    private struct WeekHours: Identifiable {
        var week: Date
        var hours: Double
        var id: Date { week }
    }

    private var weeklyHours: [WeekHours] {
        let cal = Calendar.current
        var minutes: [Date: Int] = [:]
        for m in completed {
            let date = m.completedAt ?? m.date
            let week = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? date
            minutes[week, default: 0] += m.durationMinutes
        }
        let all = minutes.map { WeekHours(week: $0.key, hours: Double($0.value) / 60) }.sorted { $0.week < $1.week }
        return Array(all.suffix(12))
    }

    private var weeklyChart: some View {
        let weeks = weeklyHours
        return VStack(alignment: .leading, spacing: 12) {
            Text("Hours per week").font(.headline)
            if weeks.isEmpty {
                Text("Finish a session to start your chart.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(weeks) { w in
                    BarMark(x: .value("Week", w.week, unit: .weekOfYear), y: .value("Hours", w.hours))
                        .foregroundStyle(Color.brand.gradient)
                        .cornerRadius(5)
                }
                .frame(height: 160)
            }
        }
        .card()
    }

    private var topicGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Topic confidence").font(.headline)
                HStack(spacing: 10) {
                    ForEach(Confidence.allCases) { c in
                        HStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3).fill(ConfidenceStyle.color(c.rawValue)).frame(width: 10, height: 10)
                            Text(c.title).font(.caption2).foregroundStyle(.secondary).fixedSize()
                        }
                    }
                }
            }
            ForEach(Curriculum.shared.sections.filter { $0.examWeight > 0 }) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.name).font(.subheadline.weight(.semibold)).foregroundStyle(SectionStyle.color(section.id))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 22), spacing: 4)], spacing: 4) {
                        ForEach(section.modules.filter { !$0.isRepeatable }) { m in
                            NavigationLink { ModuleDetailView(module: m) } label: {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(ratings[m.id].map(ConfidenceStyle.color) ?? Color.secondary.opacity(0.15))
                                    .frame(height: 22)
                            }
                            .buttonStyle(.plain)
                            .help(m.title)
                        }
                    }
                }
            }
            Text("Grey squares haven't been rated yet. Tap one to open it.").font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private var skipLog: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Skip log").font(.headline)
            if skips.isEmpty {
                Text("No skips yet.").foregroundStyle(.secondary)
            } else {
                ForEach(skips.prefix(8)) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.milestoneTitle).font(.subheadline.weight(.medium))
                        Text("\(s.reason) · \(s.scheduledFor.formatted(.dateTime.month(.abbreviated).day())) → \(s.movedTo?.formatted(.dateTime.month(.abbreviated).day()) ?? "trimmed")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if s.id != skips.prefix(8).last?.id { Divider() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var usageCard: some View {
        let month = UsageLedger.current()
        let cap = AIConfig.monthlyTokenCap
        return VStack(alignment: .leading, spacing: 10) {
            Label("AI usage this month", systemImage: "sparkles").font(.headline)
            HStack(spacing: 18) {
                VStack(alignment: .leading) {
                    Text(month.usage.total.formatted(.number.notation(.compactName))).font(.title3.bold())
                    Text("tokens").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading) {
                    Text("\(month.requests)").font(.title3.bold())
                    Text("requests").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading) {
                    Text(month.estimatedUSD, format: .currency(code: "USD").precision(.fractionLength(2))).font(.title3.bold())
                    Text("est. Claude cost").font(.caption).foregroundStyle(.secondary)
                }
            }
            if cap > 0 {
                ProgressView(value: Double(min(month.usage.total, cap)), total: Double(cap))
                Text("Monthly limit: \(cap.formatted()) tokens").font(.caption).foregroundStyle(.secondary)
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
            Text(value).font(.system(.title, design: .rounded).bold()).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
