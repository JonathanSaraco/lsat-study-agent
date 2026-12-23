import Foundation
import SwiftData

/// One shared container so the app UI, notification actions, App Intents and the menu bar use the same store.
enum Persistence {
    static let schema = Schema([Milestone.self, SkipRecord.self, ModuleProgress.self, TutorThread.self])

    static let container: ModelContainer = {
        do {
            // A new file name: the v1 store held a different model (StudySession) and is not migrated.
            let url = URL.applicationSupportDirectory.appending(path: "LSATStudy-v2.store")
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    static func inMemory() -> ModelContainer {
        // swiftlint:disable:next force_try
        try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }
}
