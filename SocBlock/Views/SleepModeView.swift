import Combine
import SwiftUI

/// Settings › Sleep Mode: when apps lock for the night, and which stay open.
/// While Sleep Mode is in force the schedule can't be edited; turning it off
/// asks you to confirm, like allowing a blocked zone.
struct SleepModeView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var confirmOff = false
    @State private var now = Date()

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    private let bufferChoices = [0, 15, 30, 45, 60, 90, 120]

    var body: some View {
        let sleep = settings.settings.sleep
        let active = sleep.activeWindow(at: now)

        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { settings.settings.sleep.isEnabled },
                    set: { on in
                        if on {
                            settings.settings.sleep.isEnabled = true
                        } else if settings.settings.sleep.activeWindow(at: Date()) != nil {
                            confirmOff = true
                        } else {
                            settings.settings.sleep.isEnabled = false
                        }
                    }
                )) {
                    Label("Sleep Mode", systemImage: "moon.zzz")
                }
            } footer: {
                Text(statusText(sleep, active: active))
            }

            Section {
                DatePicker("Bedtime", selection: time(\.bedtimeMinutes), displayedComponents: .hourAndMinute)
                DatePicker("Wake up", selection: time(\.wakeMinutes), displayedComponents: .hourAndMinute)
                Picker("Wind down", selection: value(\.windDownMinutes)) {
                    ForEach(bufferChoices, id: \.self) { Text(bufferLabel($0, before: true)).tag($0) }
                }
                Picker("Morning", selection: value(\.morningMinutes)) {
                    ForEach(bufferChoices, id: \.self) { Text(bufferLabel($0, before: false)).tag($0) }
                }
            } header: {
                Text("Schedule")
            } footer: {
                Text("Apps lock at bedtime minus the wind-down, and open again at wake-up plus the morning time.")
            }
            .disabled(active != nil)

            Section {
                NightPicker(nights: Binding(
                    get: { settings.settings.sleep.nights },
                    set: { settings.settings.sleep.nights = $0 }
                ))
                .padding(.vertical, 4)
            } header: {
                Text("Nights")
            } footer: {
                Text("A night belongs to the evening it starts on.")
            }
            .disabled(active != nil)

            Section {
                ForEach(settings.visibleServices) { service in
                    Toggle(isOn: Binding(
                        get: { settings.settings.sleep.exemptServiceIDs.contains(service.id) },
                        set: { exempt in
                            if exempt {
                                settings.settings.sleep.exemptServiceIDs.insert(service.id)
                            } else {
                                settings.settings.sleep.exemptServiceIDs.remove(service.id)
                            }
                        }
                    )) {
                        HStack(spacing: 12) {
                            ServiceIcon(symbol: service.symbol, size: 28)
                            Text(service.name)
                        }
                    }
                }
            } header: {
                Text("Stay open")
            } footer: {
                Text("These apps keep working during Sleep Mode, for example to answer messages.")
            }
            .disabled(active != nil)
        }
        .navigationTitle("Sleep Mode")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(clock) { now = $0 }
        .confirmationDialog("Turn off Sleep Mode?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off Sleep Mode", role: .destructive) {
                settings.settings.sleep.isEnabled = false
            }
        } message: {
            Text("It's your sleep time. You set this up for a reason.")
        }
    }

    private func statusText(_ sleep: SleepSchedule, active: SleepSchedule.Window?) -> String {
        guard sleep.isEnabled else {
            return "Locks the apps inside SocBlock overnight. The schedule repeats on the nights you choose."
        }
        if let active {
            let end = active.end.formatted(date: .omitted, time: .shortened)
            return "On now. Apps open again at \(end). The schedule can't be changed until then."
        }
        if let next = sleep.nextWindow(after: now) {
            let start = next.start.formatted(.dateTime.weekday(.wide).hour().minute())
            return "Next lock: \(start)."
        }
        return "Choose at least one night."
    }

    private func bufferLabel(_ minutes: Int, before: Bool) -> String {
        if minutes == 0 { return before ? "At bedtime" : "At wake-up" }
        let text = minutes < 60 || minutes % 60 != 0 ? "\(minutes) min" : "\(minutes / 60) h"
        return before ? "\(text) before" : "\(text) after"
    }

    private func value(_ keyPath: WritableKeyPath<SleepSchedule, Int>) -> Binding<Int> {
        Binding(
            get: { settings.settings.sleep[keyPath: keyPath] },
            set: { settings.settings.sleep[keyPath: keyPath] = $0 }
        )
    }

    /// A minutes-after-midnight setting as a time for `DatePicker`.
    private func time(_ keyPath: WritableKeyPath<SleepSchedule, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = settings.settings.sleep[keyPath: keyPath]
                return Calendar.current.date(
                    bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()
                ) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings.settings.sleep[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

/// Seven round buttons, one per night, starting on the locale's first weekday.
private struct NightPicker: View {
    @Binding var nights: Set<Int>
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        let names = calendar.weekdaySymbols
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }

        HStack(spacing: 6) {
            ForEach(order, id: \.self) { weekday in
                let selected = nights.contains(weekday)
                Button {
                    if selected {
                        nights.remove(weekday)
                    } else {
                        nights.insert(weekday)
                    }
                } label: {
                    Text(symbols[weekday - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Circle().fill(selected ? Color.primary : Color(.tertiarySystemFill)))
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                }
                .buttonStyle(.plain)
                .opacity(isEnabled ? 1 : 0.5)
                .accessibilityLabel(names[weekday - 1])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
