import SwiftUI

struct SettingsView: View {
    @AppStorage("showCompleted") private var showCompleted = true

    var body: some View {
        Form {
            Toggle("Show completed tasks", isOn: $showCompleted)
        }
        .padding()
        .frame(width: 350)
    }
}

#Preview {
    SettingsView()
}
