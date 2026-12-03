import Foundation
import SwiftUI

struct AppSettings: Codable {
    var services: [Service]
    var defaultMessage: String
    var hideEntryPoints: Bool
    var hasOnboarded: Bool

    static var initial: AppSettings {
        AppSettings(
            services: ServiceCatalog.builtIn,
            defaultMessage: ServiceCatalog.defaultMessage,
            hideEntryPoints: true,
            hasOnboarded: false
        )
    }
}

/// The user's choices, saved as JSON in Application Support.
@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { save() }
    }

    private let fileURL: URL

    init(fileURL: URL = SettingsStore.defaultFileURL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           var stored = try? JSONDecoder().decode(AppSettings.self, from: data) {
            stored.services = ServiceCatalog.merge(stored: stored.services)
            settings = stored
        } else {
            settings = .initial
        }
    }

    nonisolated static var defaultFileURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("settings.json")
    }

    // MARK: Queries

    var services: [Service] { settings.services }

    var visibleServices: [Service] {
        settings.services.filter(\.isEnabled)
    }

    func service(id: String) -> Service? {
        settings.services.first { $0.id == id }
    }

    /// The message for the block screen of a service, falling back to the default.
    func message(for serviceID: String) -> String {
        let own = service(id: serviceID)?.blockMessage.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !own.isEmpty { return own }
        let fallback = settings.defaultMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? ServiceCatalog.defaultMessage : fallback
    }

    func zoneName(serviceID: String, zoneID: String) -> String {
        service(id: serviceID)?.zones.first { $0.id == zoneID }?.name ?? zoneID
    }

    // MARK: Changes

    func binding(for serviceID: String) -> Binding<Service>? {
        guard let current = service(id: serviceID) else { return nil }
        return Binding(
            get: { [weak self] in self?.service(id: serviceID) ?? current },
            set: { [weak self] in self?.update($0) }
        )
    }

    func update(_ service: Service) {
        guard let index = settings.services.firstIndex(where: { $0.id == service.id }) else { return }
        settings.services[index] = service
    }

    func setVisible(_ visible: Bool, serviceID: String) {
        guard let index = settings.services.firstIndex(where: { $0.id == serviceID }) else { return }
        settings.services[index].isEnabled = visible
    }

    @discardableResult
    func addCustomService(name: String, address: String) -> Service? {
        guard let service = ServiceCatalog.customService(name: name, address: address) else { return nil }
        settings.services.append(service)
        return service
    }

    func removeService(id: String) {
        settings.services.removeAll { $0.id == id && $0.isCustom }
    }

    func moveServices(from source: IndexSet, to destination: Int) {
        settings.services.move(fromOffsets: source, toOffset: destination)
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(settings)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            assertionFailure("Could not save settings: \(error)")
        }
    }
}
