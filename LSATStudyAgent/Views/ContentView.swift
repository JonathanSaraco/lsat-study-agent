import SwiftUI
import SwiftData

struct ContentView: View {
    var body: some View {
        #if os(iOS)
        TabView {
            CalendarView()
                .tabItem { Label("Schedule", systemImage: "calendar") }
            NavigationStack {
                SettingsView()
                    .navigationTitle("Settings")
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        #else
        CalendarView()
            .frame(minWidth: 480, minHeight: 640)
        #endif
    }
}

#Preview {
    ContentView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
