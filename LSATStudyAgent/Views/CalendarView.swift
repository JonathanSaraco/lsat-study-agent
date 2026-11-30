import SwiftUI
import SwiftData

struct SkipRequest: Identifiable {
    let id: UUID
    let title: String
}

struct CalendarView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \StudySession.date) private var sessions: [StudySession]

    @State private var selectedDate = Date()
    @State private var displayedMonth = Date()
    @State private var skipRequest: SkipRequest?

    private var calendar: Calendar { .current }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                monthHeader
                weekdayHeader
                monthGrid
                Divider()
                dayList
            }
            .padding(.horizontal)
            .navigationTitle("Study Schedule")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Shuffle upcoming sessions", systemImage: "shuffle") {
                            ScheduleEngine.shuffleUpcoming(context: context)
                        }
                        Button("Rebuild schedule", systemImage: "arrow.clockwise") {
                            ScheduleEngine.rebuild(context: context)
                        }
                    } label: {
                        Label("Schedule", systemImage: "calendar.badge.clock")
                    }
                }
            }
            .sheet(item: $skipRequest) { request in
                SkipSheet(title: request.title) { reason in
                    ScheduleEngine.skip(sessionID: request.id, reason: reason, context: context)
                }
            }
            .task {
                if sessions.isEmpty { ScheduleEngine.rebuild(context: context) }
                await NotificationManager.shared.rescheduleAll(context: context)
            }
        }
    }

    // MARK: Month navigation

    private var monthHeader: some View {
        HStack {
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                .font(.title3.weight(.semibold))
            Spacer()
            Button("Today") {
                selectedDate = Date()
                displayedMonth = Date()
            }
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
        }
        .buttonStyle(.borderless)
    }

    private func shiftMonth(_ delta: Int) {
        displayedMonth = calendar.date(byAdding: .month, value: delta, to: displayedMonth) ?? displayedMonth
    }

    // MARK: Month grid

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthDays: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth),
              let dayCount = calendar.range(of: .day, in: .month, for: displayedMonth)?.count else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let offset = (firstWeekday - calendar.firstWeekday + 7) % 7
        var result: [Date?] = Array(repeating: nil, count: offset)
        for day in 0..<dayCount {
            result.append(calendar.date(byAdding: .day, value: day, to: interval.start))
        }
        return result
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
            ForEach(Array(monthDays.enumerated()), id: \.offset) { _, date in
                if let date {
                    dayCell(date)
                } else {
                    Color.clear.frame(height: 44)
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let daySessions = sessions(on: date)

        return Button {
            selectedDate = date
        } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.body.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(isSelected ? Color.accentColor : Color.clear))
                    .overlay(Circle().stroke(isToday && !isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5))
                HStack(spacing: 2) {
                    ForEach(daySessions.prefix(3), id: \.id) { session in
                        Circle().fill(dotColor(for: session)).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func dotColor(for session: StudySession) -> Color {
        switch session.status {
        case .planned: session.topic.color
        case .completed: .green
        case .skipped: .orange
        }
    }

    private func sessions(on date: Date) -> [StudySession] {
        sessions.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    // MARK: Selected day

    private var dayList: some View {
        let daySessions = sessions(on: selectedDate)
        return List {
            Section(selectedDate.formatted(date: .complete, time: .omitted)) {
                if daySessions.isEmpty {
                    Text("No study session scheduled.")
                        .foregroundStyle(.secondary)
                }
                ForEach(daySessions, id: \.id) { session in
                    SessionRow(
                        session: session,
                        onComplete: { ScheduleEngine.markCompleted(session, context: context) },
                        onSkip: { requestSkip(session) }
                    )
                    .swipeActions(edge: .trailing) {
                        if session.status == .planned {
                            Button { requestSkip(session) } label: { Label("Skip", systemImage: "forward.fill") }
                                .tint(.orange)
                            Button { ScheduleEngine.markCompleted(session, context: context) } label: { Label("Done", systemImage: "checkmark") }
                                .tint(.green)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func requestSkip(_ session: StudySession) {
        skipRequest = SkipRequest(id: session.id, title: session.topic.title)
    }
}

struct SessionRow: View {
    let session: StudySession
    var onComplete: () -> Void
    var onSkip: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: session.topic.systemImage)
                .foregroundStyle(session.topic.color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.topic.title).font(.headline)
                Text("\(session.date.formatted(date: .omitted, time: .shortened)) · \(session.durationMinutes) min")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if session.status == .skipped, let reason = session.skipReason {
                    Text("Skipped: \(reason)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            switch session.status {
            case .completed:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .skipped:
                Image(systemName: "forward.fill").foregroundStyle(.orange)
            case .planned:
                Menu {
                    Button("Mark done", systemImage: "checkmark", action: onComplete)
                    Button("Skip…", systemImage: "forward.fill", action: onSkip)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    CalendarView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
