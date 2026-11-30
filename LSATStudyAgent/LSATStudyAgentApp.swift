import SwiftUI

@main
struct LSATStudyAgentApp: App {
    init() {
        NotificationManager.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(Persistence.container)

        #if os(macOS)
        Settings {
            SettingsView()
                .frame(width: 480, height: 560)
        }
        .modelContainer(Persistence.container)
        #endif
    }
}
