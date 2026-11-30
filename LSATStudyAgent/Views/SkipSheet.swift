import SwiftUI

struct SkipRequest: Identifiable {
    let id: UUID
    let title: String
}

struct SkipSheet: View {
    let title: String
    var onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""

    private let quickReasons = ["Too tired", "Busy with work or school", "Not feeling well", "Need a break", "Something came up"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Why are you skipping \(title)?") {
                    ForEach(quickReasons, id: \.self) { quick in
                        Button {
                            reason = quick
                        } label: {
                            HStack {
                                Text(quick)
                                Spacer()
                                if reason == quick { Image(systemName: "checkmark") }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    TextField("Or write your own reason", text: $reason, axis: .vertical)
                }
                Section {
                    Text("This topic goes back into your rotation and the rest of your schedule is shuffled.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Skip study")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") {
                        onConfirm(reason)
                        dismiss()
                    }
                    .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

#Preview {
    SkipSheet(title: "Logical Reasoning") { _ in }
}
