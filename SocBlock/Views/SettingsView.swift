import SwiftUI

/// The Settings tab.
struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @State private var showAddService = false
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(settings.services) { service in
                        NavigationLink {
                            ServiceSettingsView(serviceID: service.id)
                        } label: {
                            ServiceSettingsRow(service: service)
                        }
                    }
                    Button {
                        showAddService = true
                    } label: {
                        Label("Add a website", systemImage: "plus")
                    }
                } header: {
                    Text("Apps")
                } footer: {
                    Text("Apps you show appear on the Apps tab. Blocked zones apply everywhere inside SocBlock, even when a link comes from another app.")
                }

                Section {
                    TextField(ServiceCatalog.defaultMessage, text: $settings.settings.defaultMessage, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Default block message")
                } footer: {
                    Text("Shown for apps that don't have their own message. Each app's message is set on its page above.")
                }

                Section {
                    Toggle("Hide entry points", isOn: $settings.settings.hideEntryPoints)
                } footer: {
                    Text("Hides buttons and shelves that lead into blocked zones, such as the Reels tab or Shorts shelves. Blocked zones stay closed either way. Takes effect the next time you open an app.")
                }

                Section {
                    NavigationLink {
                        HideAppsGuideView()
                    } label: {
                        Label("Hide the original apps", systemImage: "eye.slash")
                    }
                    Button {
                        SystemActions.composeMessage()
                    } label: {
                        Label("New message", systemImage: "message")
                    }
                } header: {
                    Text("Help")
                }

                Section {
                    Button("Reset statistics", role: .destructive) {
                        confirmReset = true
                    }
                } footer: {
                    Text("SocBlock \(appVersion). Settings and statistics stay on this device.")
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showAddService) {
                AddServiceView()
                    .environmentObject(settings)
            }
            .confirmationDialog("Reset statistics?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset statistics", role: .destructive) {
                    stats.reset()
                }
            } message: {
                Text("This deletes all recorded time, opens and attempts on this device.")
            }
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

private struct ServiceSettingsRow: View {
    let service: Service

    var body: some View {
        HStack(spacing: 12) {
            ServiceIcon(symbol: service.symbol, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.name)
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var summary: String {
        let shown = service.isEnabled ? "On Apps tab" : "Hidden"
        let zones = service.enabledZoneCount
        return zones == 0 ? shown : "\(shown) · \(Format.count(zones, "zone", "zones")) blocked"
    }
}

/// One service: visibility, blocked zones, custom rules and its block message.
struct ServiceSettingsView: View {
    let serviceID: String

    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var newRule = ""
    @State private var ruleError: String?
    @State private var pendingDisable: RestrictedZone?
    @State private var pendingRemoval: RestrictedZone?
    @State private var confirmDeleteService = false
    @State private var showPreview = false

    var body: some View {
        if let service = settings.binding(for: serviceID) {
            form(service)
        } else {
            Text("This app was removed.")
                .foregroundStyle(.secondary)
        }
    }

    private func form(_ service: Binding<Service>) -> some View {
        let current = service.wrappedValue
        let builtInZones = current.zones.filter { !$0.isCustom }
        let customZones = current.zones.filter(\.isCustom)

        return Form {
            Section {
                HStack(spacing: 14) {
                    ServiceIcon(symbol: current.symbol, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.name)
                            .font(.title3.weight(.semibold))
                        Text(current.displayHost)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                Toggle("Show on Apps tab", isOn: service.isEnabled)
            }

            Section {
                if builtInZones.isEmpty && customZones.isEmpty {
                    Text("No zones yet. Add a rule below.")
                        .foregroundStyle(.secondary)
                }
                ForEach(builtInZones) { zone in
                    zoneToggle(zone)
                }
                ForEach(customZones) { zone in
                    zoneToggle(zone)
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                pendingRemoval = zone
                            }
                        }
                }
            } header: {
                Text("Blocked zones")
            } footer: {
                Text("Blocked zones can't be opened. Turning one off asks you to confirm.")
            }

            Section {
                TextField("Path, for example /live", text: $newRule)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onSubmit(addRule)
                Button("Add rule", action: addRule)
                    .disabled(newRule.trimmingCharacters(in: .whitespaces).isEmpty)
                if let ruleError {
                    Text(ruleError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Add a rule")
            } footer: {
                Text("/live blocks /live and everything under it. /live* blocks every path starting with /live. * stands for one part of a path, as in /*/reels. Start with regex: to write a regular expression.")
            }

            Section {
                TextField(settings.settings.defaultMessage, text: service.blockMessage, axis: .vertical)
                    .lineLimit(2...6)
                Button("Preview") {
                    showPreview = true
                }
            } header: {
                Text("Block message")
            } footer: {
                Text("Shown when someone tries to open a blocked zone in \(current.name). Leave empty to use the default message.")
            }

            if current.isCustom {
                Section {
                    Button("Remove \(current.name)", role: .destructive) {
                        confirmDeleteService = true
                    }
                }
            }
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Allow \(pendingDisable?.name ?? "this zone") again?",
            isPresented: isPresent($pendingDisable),
            titleVisibility: .visible,
            presenting: pendingDisable
        ) { zone in
            Button("Allow \(zone.name)", role: .destructive) {
                setZone(zone.id, enabled: false)
            }
        } message: { _ in
            Text("You blocked this for a reason. It opens normally once allowed.")
        }
        .confirmationDialog(
            "Remove this rule?",
            isPresented: isPresent($pendingRemoval),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { zone in
            Button("Remove \(zone.name)", role: .destructive) {
                removeZone(zone.id)
            }
        } message: { _ in
            Text("The path opens normally once the rule is gone.")
        }
        .confirmationDialog("Remove \(current.name)?", isPresented: $confirmDeleteService, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                dismiss()
                settings.removeService(id: serviceID)
            }
        }
        .sheet(isPresented: $showPreview) {
            BlockedView(
                zoneName: current.zones.first(where: \.isEnabled)?.name ?? "This zone",
                serviceName: current.name,
                message: settings.message(for: serviceID),
                attemptsToday: 1,
                onBack: { showPreview = false }
            )
        }
    }

    private func zoneToggle(_ zone: RestrictedZone) -> some View {
        Toggle(isOn: Binding(
            get: { zone.isEnabled },
            set: { enabled in
                if enabled {
                    setZone(zone.id, enabled: true)
                } else {
                    pendingDisable = zone
                }
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(zone.name)
                Text(zone.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func isPresent(_ item: Binding<RestrictedZone?>) -> Binding<Bool> {
        Binding(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )
    }

    private func setZone(_ zoneID: String, enabled: Bool) {
        guard var service = settings.service(id: serviceID),
              let index = service.zones.firstIndex(where: { $0.id == zoneID })
        else { return }
        service.zones[index].isEnabled = enabled
        settings.update(service)
    }

    private func removeZone(_ zoneID: String) {
        guard var service = settings.service(id: serviceID) else { return }
        service.zones.removeAll { $0.id == zoneID && $0.isCustom }
        settings.update(service)
    }

    private func addRule() {
        let input = newRule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        guard let zone = ServiceCatalog.customZone(from: input) else {
            ruleError = "That rule isn't valid. Try a path such as /live."
            return
        }
        guard var service = settings.service(id: serviceID) else { return }
        service.zones.append(zone)
        settings.update(service)
        newRule = ""
        ruleError = nil
    }
}

/// Adds any website as an app.
struct AddServiceView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Address, for example example.com", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                } footer: {
                    Text("The website opens inside SocBlock. Add blocked zones from its page after saving.")
                }
                if let error {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Add a website")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func add() {
        if settings.addCustomService(name: name, address: address) != nil {
            dismiss()
        } else {
            error = "Enter a web address such as example.com."
        }
    }
}
