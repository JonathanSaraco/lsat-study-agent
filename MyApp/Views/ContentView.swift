import SwiftUI

struct ContentView: View {
    @Environment(TaskStore.self) private var store
    @State private var newTask = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.tasks, id: \.self) { task in
                    Text(task)
                }
                .onDelete(perform: store.remove)
            }
            .navigationTitle("Tasks")
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("New task", text: $newTask)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addTask)
                    Button("Add", action: addTask)
                }
                .padding()
                .background(.bar)
            }
        }
    }

    private func addTask() {
        store.add(newTask)
        newTask = ""
    }
}

#Preview {
    ContentView()
        .environment(TaskStore())
}
