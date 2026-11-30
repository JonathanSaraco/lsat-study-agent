import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \StudySession.date) private var sessions: [StudySession]

    private var calendar: Calendar { .current }

    private var todaySessions: [StudySession] {
        sessions.filter { calendar.isDateInToday($0.date) }
    }

    private var nextSession: StudySession? {
        let start = calendar.startOfDay(for: Date())
        return sessions.first { $0.status == .planned && $0.date >= start }
    }

    private var greeting: String {
        switch calendar.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let next = nextSession {
                        HeroCard(session: next)
                    } else {
                        emptyHero
                    }
                    weekStrip
                    todaySection
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color.appBackground)
            .navigationTitle("Today")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private var header: some View {
        let streak = StudyStats.streak(sessions)
        return VStack(alignment: .leading, spacing: 4) {
            Text(greeting).font(.largeTitle.bold())
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").foregroundStyle(.orange)
                Text(streak == 0 ? "Complete a session to start a streak" : "\(streak)-day streak")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("No upcoming sessions", systemImage: "calendar.badge.plus")
                .font(.headline)
            Text("Build a schedule from your study days and time in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Build my schedule") {
                ScheduleEngine.rebuild(context: context)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var weekStrip: some View {
        let start = calendar.startOfDay(for: Date())
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                WeekDayCell(day: day, sessions: sessions.filter { calendar.isDate($0.date, inSameDayAs: day) })
            }
        }
        .card()
    }

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Today").font(.title3.bold())
            if todaySessions.isEmpty {
                Text("Nothing scheduled today. Enjoy the rest day.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            } else {
                VStack(spacing: 0) {
                    ForEach(todaySessions, id: \.id) { session in
                        SessionRow(session: session)
                        if session.id != todaySessions.last?.id { Divider() }
                    }
                }
                .card()
            }
        }
    }
}

struct HeroCard: View {
    let session: StudySession
    @Environment(\.modelContext) private var context
    @Environment(\.requestSkip) private var requestSkip

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Up next")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .opacity(0.85)
            HStack(spacing: 14) {
                Image(systemName: session.topic.systemImage)
                    .font(.system(size: 34, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.topic.title).font(.title2.bold())
                    Text("\(session.date.relativeDayTitle) · \(session.date.formatted(date: .omitted, time: .shortened)) · \(session.durationMinutes) min")
                        .font(.subheadline)
                        .opacity(0.9)
                }
            }
            HStack(spacing: 10) {
                Button {
                    ScheduleEngine.markCompleted(session, context: context)
                } label: {
                    Label("Mark done", systemImage: "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white, in: Capsule())
                        .foregroundStyle(session.topic.color)
                }
                .buttonStyle(.plain)

                Button {
                    requestSkip(session)
                } label: {
                    Label("Skip", systemImage: "forward.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.22), in: Capsule())
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Color.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [session.topic.color, session.topic.color.opacity(0.65)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }
}

struct WeekDayCell: View {
    let day: Date
    let sessions: [StudySession]

    private var dotColor: Color {
        if sessions.contains(where: { $0.status == .completed }) { return .green }
        if sessions.contains(where: { $0.status == .skipped }) { return .orange }
        if let planned = sessions.first(where: { $0.status == .planned }) { return planned.topic.color }
        return Color.secondary.opacity(0.25)
    }

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        VStack(spacing: 6) {
            Text(day.formatted(.dateTime.weekday(.narrow)))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(day.formatted(.dateTime.day()))
                .font(.headline)
            Circle().fill(dotColor).frame(width: 7, height: 7)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(isToday ? Color.accentColor.opacity(0.12) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

#Preview {
    TodayView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
