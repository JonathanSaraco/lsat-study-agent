import SwiftUI
import SwiftData

enum ScheduleFilter: String, CaseIterable, Identifiable {
    case upcoming, completed, skipped, all

    var id: Self { self }

    var title: String {
        switch self {
        case .upcoming: "Upcoming"
        case .completed: "Completed"
        case .skipped: "Skipped"
        case .all: "All sessions"
        }
    }
}

struct ScheduleView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("scheduleShowsCalendar") private var showsCalendar = false
    @State private var filter: ScheduleFilter = .upcoming

    var body: some View {
        NavigationStack {
            Group {
                if showsCalendar {
                    MonthCalendarView()
                } else {
                    SessionListView(filter: filter)
                }
            }
            .navigationTitle("Schedule")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation(.snappy) { showsCalendar.toggle() }
                    } label: {
                        Label(showsCalendar ? "List" : "Calendar",
                              systemImage: showsCalendar ? "list.bullet" : "calendar")
                    }
                    .help(showsCalendar ? "Show as list" : "Show as calendar")
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if !showsCalendar {
                            Picker("Show", selection: $filter) {
                                ForEach(ScheduleFilter.allCases) { Text($0.title).tag($0) }
                            }
                        }
                        Button("Shuffle upcoming sessions", systemImage: "shuffle") {
                            ScheduleEngine.shuffleUpcoming(context: context)
                        }
                        Button("Rebuild schedule", systemImage: "arrow.clockwise") {
                            ScheduleEngine.rebuild(context: context)
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
    }
}

private struct DayGroup: Identifiable {
    let day: Date
    let items: [StudySession]
    var id: Date { day }
}

struct SessionListView: View {
    let filter: ScheduleFilter
    @Query(sort: \StudySession.date) private var sessions: [StudySession]

    private var calendar: Calendar { .current }

    private var filtered: [StudySession] {
        let start = calendar.startOfDay(for: Date())
        switch filter {
        case .upcoming: return sessions.filter { $0.status == .planned && $0.date >= start }
        case .completed: return sessions.filter { $0.status == .completed }
        case .skipped: return sessions.filter { $0.status == .skipped }
        case .all: return sessions
        }
    }

    private var groups: [DayGroup] {
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.date) }
        let ascending = filter == .upcoming || filter == .all
        let days = grouped.keys.sorted { ascending ? $0 < $1 : $0 > $1 }
        return days.map { DayGroup(day: $0, items: (grouped[$0] ?? []).sorted { $0.date < $1.date }) }
    }

    private var emptyMessage: String {
        switch filter {
        case .upcoming: "Nothing planned. Use the menu to rebuild your schedule."
        case .completed: "Finished sessions will show up here."
        case .skipped: "Skipped sessions and your reasons will show up here."
        case .all: "No sessions yet."
        }
    }

    var body: some View {
        if groups.isEmpty {
            ContentUnavailableView(filter.title, systemImage: "calendar", description: Text(emptyMessage))
        } else {
            List {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items, id: \.id) { SessionRow(session: $0) }
                    } header: {
                        Text(group.day.relativeDayTitle)
                            .font(.headline)
                            .textCase(nil)
                    }
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #else
            .listStyle(.inset)
            #endif
        }
    }
}
