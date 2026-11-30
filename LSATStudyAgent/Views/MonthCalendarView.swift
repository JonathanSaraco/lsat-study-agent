import SwiftUI
import SwiftData

struct MonthCalendarView: View {
    @Query(sort: \StudySession.date) private var sessions: [StudySession]
    @State private var selectedDate = Date()
    @State private var displayedMonth = Date()

    private var calendar: Calendar { .current }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    monthHeader
                    weekdayHeader
                    monthGrid
                }
                .card()

                dayCard
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground)
    }

    // MARK: Header

    private var monthHeader: some View {
        HStack {
            Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                .font(.title3.weight(.semibold))
            Spacer()
            Button("Today") {
                selectedDate = Date()
                displayedMonth = Date()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
        }
        .buttonStyle(.borderless)
    }

    private func shiftMonth(_ delta: Int) {
        withAnimation(.snappy) {
            displayedMonth = calendar.date(byAdding: .month, value: delta, to: displayedMonth) ?? displayedMonth
        }
    }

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

    // MARK: Grid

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

    private var dayCard: some View {
        let daySessions = sessions(on: selectedDate)
        return VStack(alignment: .leading, spacing: 10) {
            Text(selectedDate.formatted(date: .complete, time: .omitted))
                .font(.headline)
            if daySessions.isEmpty {
                Text("No study session scheduled.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(daySessions, id: \.id) { session in
                    SessionRow(session: session)
                    if session.id != daySessions.last?.id { Divider() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

#Preview {
    MonthCalendarView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
