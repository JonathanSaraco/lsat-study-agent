import SwiftUI
import SwiftData

@main
struct LSATStudyAgentApp: App {
    @State private var router = AppRouter.shared

    init() {
        NotificationManager.shared.configure()
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environment(router)
                .tint(.brand)
        }
        .modelContainer(Persistence.container)
        #if os(iOS)
        .backgroundTask(.appRefresh(PlanCoordinator.refreshTaskID)) {
            await PlanCoordinator.backgroundRefresh()
        }
        #endif

        #if os(macOS)
        Settings {
            NavigationStack { SettingsView() }
                .frame(width: 520, height: 640)
                .environment(router)
        }
        .modelContainer(Persistence.container)

        MenuBarExtra("LSAT Study", systemImage: "graduationcap.fill") {
            MenuBarView()
                .environment(router)
                .tint(.brand)
        }
        .menuBarExtraStyle(.window)
        .modelContainer(Persistence.container)
        #endif
    }
}
