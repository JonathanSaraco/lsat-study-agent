import SwiftUI

@main
struct LSATStudyAgentApp: App {
    @State private var store = TaskStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                #if os(macOS)
                .frame(minWidth: 400, minHeight: 500)
                #endif
        }
        #if os(macOS)
        Settings {
            SettingsView()
        }
        #endif
    }
}
