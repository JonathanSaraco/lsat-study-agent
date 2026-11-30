import Testing
@testable import LSATStudyAgent

struct TaskStoreTests {
    @Test func addTrimsAndAppends() {
        let store = TaskStore(tasks: [])
        store.add("  Write tests  ")
        #expect(store.tasks == ["Write tests"])
    }

    @Test func addIgnoresBlank() {
        let store = TaskStore(tasks: [])
        store.add("   ")
        #expect(store.tasks.isEmpty)
    }

    @Test func removeDeletesAtOffsets() {
        let store = TaskStore(tasks: ["a", "b", "c"])
        store.remove(at: IndexSet(integer: 1))
        #expect(store.tasks == ["a", "c"])
    }
}
