import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @AppStorage("planShowsCalendar") private var showsCalendar = false
    @State private var filter: Filter = .upcoming
    @State private var editing = false
    @Query(sort: \Milestone.date) private var milestones: [Milestone]

    enum Filter: String, CaseIterable, Identifiable {
        case upcoming, done, all
        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    var body: some View {
        NavigationStack {
            Group {
                if showsCalendar { MonthCalendarView() } else { timeline }
            }
            .background(Color.appBackground)
            .navigationTitle("Plan")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { withAnimation(.snappy) { showsCalendar.toggle() } } label: {
                        Label(showsCalendar ? "Timeline" : "Calendar", systemImage: showsCalendar ? "list.bullet" : "calendar")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Edit plan…", systemImage: "slider.horizontal.3") { editing = true }
                        if AppPrefs.calendarSync {
                            Button("Sync to Calendar now", systemImage: "arrow.triangle.2.circlepath") {
                                Task { await CalendarSync.shared.sync(context) }
                            }
                        }
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $editing) {
                NavigationStack { PlanSetupView() }
                #if os(macOS)
                    .frame(minWidth: 560, minHeight: 680)
                #endif
            }
        }
    }

    private var visible: [Milestone] {
        switch filter {
        case .upcoming: milestones.filter { $0.status == .planned && !$0.isExtra }
        case .done: milestones.filter { $0.status == .completed }.reversed()
        case .all: milestones
        }
    }

    private var weeks: [(start: Date, items: [Milestone])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: visible) { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
        let keys = grouped.keys.sorted { filter == .done ? $0 > $1 : $0 < $1 }
        return keys.map { ($0, grouped[$0] ?? []) }
    }

    private var timeline: some View {
        List {
            Section { PlanSummaryCard().listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            Section {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if visible.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "calendar",
                                       description: Text(filter == .done ? "Completed sessions show up here." : "Build a plan from Edit plan."))
            }
            ForEach(weeks, id: \.start) { week in
                Section {
                    ForEach(week.items) { m in
                        Button { router.focusedMilestoneID = m.id } label: { MilestoneRow(milestone: m, showsDay: true) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    weekHeader(week.start, count: week.items.count)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
    }

    private func weekHeader(_ start: Date, count: Int) -> some View {
        let cal = Calendar.current
        let label: String
        if cal.isDate(start, equalTo: Date(), toGranularity: .weekOfYear) { label = "This week" }
        else if let next = cal.date(byAdding: .weekOfYear, value: 1, to: Date()), cal.isDate(start, equalTo: next, toGranularity: .weekOfYear) { label = "Next week" }
        else { label = "Week of \(start.formatted(.dateTime.month(.abbreviated).day()))" }
        return HStack {
            Text(label).font(.headline).textCase(nil)
            Spacer()
            Text("\(count) session\(count == 1 ? "" : "s")").font(.caption).textCase(nil)
        }
    }
}

struct PlanSummaryCard: View {
    @Query(sort: \Milestone.date) private var milestones: [Milestone]

    var body: some View {
        let settings = PlanSettings.load()
        let scheduled = milestones.filter { !$0.isExtra && $0.status != .dropped }
        let done = scheduled.filter { $0.status == .completed }.count
        let modules = Set(scheduled.flatMap(\.moduleIDs)).intersection(Curriculum.shared.learningModules.map(\.id)).count
        let format = settings.flatMap { Curriculum.shared.format(for: $0.testDate) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.map { "LSAT · \($0.testDate.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))" } ?? "No test date")
                        .font(.headline)
                    if let s = settings {
                        Text("\(s.frequency.title) at \(Calendar.current.date(bySettingHour: s.startMinutes / 60, minute: s.startMinutes % 60, second: 0, of: Date())?.shortTime ?? "") · \(s.sessionMinutes) min")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            HStack(spacing: 18) {
                metric("\(done)/\(scheduled.count)", "sessions done")
                metric("\(modules)/\(Curriculum.shared.learningModules.count)", "topics planned")
                metric("\(scheduled.filter { $0.kind == .fullTest || $0.kind == .diagnostic }.count)", "practice tests")
            }
            if let format { Label(format.name, systemImage: "doc.text").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct MonthCalendarView: View {
    @Query(sort: \Milestone.date) private var milestones: [Milestone]
    @Environment(AppRouter.self) private var router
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
            .pageColumn(720)
        }
    }

    private var monthHeader: some View {
        HStack {
            Text(displayedMonth.formatted(.dateTime.month(.wide).year())).font(.title3.weight(.semibold))
            Spacer()
            Button("Today") { selectedDate = Date(); displayedMonth = Date() }
                .buttonStyle(.bordered).controlSize(.small)
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
        }
        .buttonStyle(.borderless)
    }

    private func shift(_ delta: Int) {
        withAnimation(.snappy) { displayedMonth = calendar.date(byAdding: .month, value: delta, to: displayedMonth) ?? displayedMonth }
    }

    private var weekdayHeader: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return HStack(spacing: 0) {
            ForEach(Array((symbols[shift...] + symbols[..<shift]).enumerated()), id: \.offset) { _, s in
                Text(s).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
    }

    private var monthDays: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth),
              let count = calendar.range(of: .day, in: .month, for: displayedMonth)?.count else { return [] }
        let offset = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: offset) + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
            ForEach(Array(monthDays.enumerated()), id: \.offset) { _, date in
                if let date { dayCell(date) } else { Color.clear.frame(height: 46) }
            }
        }
    }

    private func items(on date: Date) -> [Milestone] {
        milestones.filter { calendar.isDate($0.date, inSameDayAs: date) && $0.status != .dropped }
    }

    private func dayCell(_ date: Date) -> some View {
        let selected = calendar.isDate(date, inSameDayAs: selectedDate)
        let today = calendar.isDateInToday(date)
        let isTest = PlanSettings.load().map { calendar.isDate($0.testDate, inSameDayAs: date) } ?? false
        return Button { selectedDate = date } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.body.weight(today || isTest ? .bold : .regular))
                    .foregroundStyle(selected ? .white : isTest ? Color.red : .primary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(selected ? Color.brand : .clear))
                    .overlay(Circle().stroke(isTest ? Color.red : today && !selected ? Color.brand : .clear, lineWidth: 1.5))
                HStack(spacing: 2) {
                    ForEach(items(on: date).prefix(3)) { m in
                        Circle().fill(m.status == .completed ? .green : SectionStyle.color(m.sectionID)).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var dayCard: some View {
        let list = items(on: selectedDate)
        return VStack(alignment: .leading, spacing: 10) {
            Text(selectedDate.formatted(date: .complete, time: .omitted)).font(.headline)
            if PlanSettings.load().map({ calendar.isDate($0.testDate, inSameDayAs: selectedDate) }) ?? false {
                Label("LSAT test day", systemImage: "flag.checkered").foregroundStyle(.red)
            }
            if list.isEmpty {
                Text("No study session.").foregroundStyle(.secondary)
            } else {
                ForEach(list) { m in
                    Button { router.focusedMilestoneID = m.id } label: { MilestoneRow(milestone: m) }.buttonStyle(.plain)
                    if m.id != list.last?.id { Divider() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
