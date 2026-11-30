import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context

    @AppStorage(StudyPreferences.Key.notificationsEnabled) private var notificationsEnabled = false
    @AppStorage(StudyPreferences.Key.startMinutes) private var startMinutes = StudyPreferences().startMinutes
    @AppStorage(StudyPreferences.Key.sessionMinutes) private var sessionMinutes = StudyPreferences().sessionMinutes
    @AppStorage(StudyPreferences.Key.daysMask) private var daysMask = StudyPreferences().daysMask
    @AppStorage(StudyPreferences.Key.leadMinutes) private var leadMinutes = StudyPreferences().leadMinutes

    @State private var showDenied = false
    @State private var showRebuilt = false

    private var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday - 1
        return (0..<7).map { (first + $0) % 7 + 1 }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        Form {
            Section {
                DatePicker(selection: timeBinding, displayedComponents: .hourAndMinute) {
                    Label("Study time", systemImage: "clock")
                }
                Stepper(value: $sessionMinutes, in: 15...180, step: 15) {
                    Label("Session length: \(sessionMinutes) min", systemImage: "hourglass")
                }
            } header: {
                Text("Schedule")
            }

            Section {
                ForEach(orderedWeekdays, id: \.self) { weekday in
                    Toggle(Calendar.current.weekdaySymbols[weekday - 1], isOn: dayBinding(weekday))
                }
                Button {
                    ScheduleEngine.rebuild(context: context)
                    showRebuilt = true
                } label: {
                    Label("Rebuild schedule with these settings", systemImage: "arrow.clockwise")
                }
                .disabled(daysMask == 0)
            } header: {
                Text("Study days")
            } footer: {
                Text(daysMask == 0 ? "Choose at least one study day."
                                   : "Time, length and days apply the next time the schedule is rebuilt.")
            }

            Section {
                Toggle(isOn: $notificationsEnabled) {
                    Label("Study reminders", systemImage: "bell.badge")
                }
                Picker(selection: $leadMinutes) {
                    Text("At start time").tag(0)
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) min before").tag($0) }
                } label: {
                    Label("Remind me", systemImage: "alarm")
                }
                .disabled(!notificationsEnabled)
                Button {
                    Task { await NotificationManager.shared.sendTest(context: context) }
                } label: {
                    Label("Send a test notification", systemImage: "paperplane")
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Each reminder has a Skip study action where you enter a reason. The test uses your next planned session, so skipping it really skips that session.")
            }

            Section("About") {
                LabeledContent("Version", value: version)
            }
        }
        .formStyle(.grouped)
        .onChange(of: notificationsEnabled) { _, enabled in
            Task {
                if enabled {
                    let granted = await NotificationManager.shared.requestAuthorization()
                    if !granted {
                        notificationsEnabled = false
                        showDenied = true
                        return
                    }
                }
                await NotificationManager.shared.rescheduleAll(context: context)
            }
        }
        .onChange(of: leadMinutes) { _, _ in
            Task { await NotificationManager.shared.rescheduleAll(context: context) }
        }
        .alert("Notifications are turned off", isPresented: $showDenied) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Allow notifications for this app in your system settings, then turn reminders on again.")
        }
        .alert("Schedule rebuilt", isPresented: $showRebuilt) {
            Button("OK", role: .cancel) {}
        }
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: startMinutes / 60, minute: startMinutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                startMinutes = (c.hour ?? 19) * 60 + (c.minute ?? 0)
            }
        )
    }

    private func dayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding(
            get: { daysMask & (1 << (weekday - 1)) != 0 },
            set: { isOn in
                if isOn { daysMask |= 1 << (weekday - 1) } else { daysMask &= ~(1 << (weekday - 1)) }
            }
        )
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: StudySession.self, inMemory: true)
}
