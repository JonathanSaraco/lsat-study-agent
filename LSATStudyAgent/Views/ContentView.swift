import SwiftUI
import SwiftData

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case today, schedule, progress, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .schedule: "Schedule"
        case .progress: "Progress"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max.fill"
        case .schedule: "calendar"
        case .progress: "chart.bar.fill"
        case .settings: "gearshape.fill"
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @State private var skipRequest: SkipRequest?
    @State private var selection: AppTab? = .today

    var body: some View {
        platformRoot
            .environment(\.requestSkip, { session in
                skipRequest = SkipRequest(id: session.id, title: session.topic.title)
            })
            .sheet(item: $skipRequest) { request in
                SkipSheet(title: request.title) { reason in
                    ScheduleEngine.skip(sessionID: request.id, reason: reason, context: context)
                }
            }
            .task {
                let count = (try? context.fetchCount(FetchDescriptor<StudySession>())) ?? 0
                if count == 0 { ScheduleEngine.rebuild(context: context) }
                await NotificationManager.shared.rescheduleAll(context: context)
            }
    }

    @ViewBuilder private var platformRoot: some View {
        #if os(iOS)
        TabView {
            ForEach(AppTab.allCases) { tab in
                destination(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
            }
        }
        #else
        NavigationSplitView {
            List(AppTab.allCases, selection: $selection) { tab in
                Label(tab.title, systemImage: tab.symbol)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 260)
        } detail: {
            destination(selection ?? .today)
        }
        .frame(minWidth: 900, minHeight: 620)
        #endif
    }

    @ViewBuilder private func destination(_ tab: AppTab) -> some View {
        switch tab {
        case .today: TodayView()
        case .schedule: ScheduleView()
        case .progress: StatsView()
        case .settings:
            NavigationStack {
                SettingsView().navigationTitle("Settings")
            }
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
