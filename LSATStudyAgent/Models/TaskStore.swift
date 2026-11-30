import Foundation
import Observation

@Observable
final class TaskStore {
    var tasks: [String]

    init(tasks: [String] = ["Learn SwiftUI", "Ship an app"]) {
        self.tasks = tasks
    }

    func add(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        tasks.append(trimmed)
    }

    func remove(at offsets: IndexSet) {
        tasks.remove(atOffsets: offsets)
    }
}
