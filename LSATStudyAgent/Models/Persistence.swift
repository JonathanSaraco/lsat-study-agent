import SwiftData

/// One shared container so the app UI and notification actions use the same store.
enum Persistence {
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: StudySession.self)
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()
}
