import Foundation
import SwiftUI

struct AppSettings: Codable {
    var services: [Service]
    var defaultMessage: String
    var hideEntryPoints: Bool
    var hasOnboarded: Bool
    var sleep = SleepSchedule()
    /// The app to open when SocBlock starts, if any.
    var launchServiceID: String?

    init(
        services: [Service],
        defaultMessage: String,
        hideEntryPoints: Bool,
        hasOnboarded: Bool,
        sleep: SleepSchedule = SleepSchedule(),
        launchServiceID: String? = nil
    ) {
        self.services = services
        self.defaultMessage = defaultMessage
        self.hideEntryPoints = hideEntryPoints
        self.hasOnboarded = hasOnboarded
        self.sleep = sleep
        self.launchServiceID = launchServiceID
    }

    private enum CodingKeys: String, CodingKey {
        case services, defaultMessage, hideEntryPoints, hasOnboarded, sleep, launchServiceID
    }

    /// Settings saved by 1.x have no Sleep Mode or launch app; they still decode.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        services = try container.decode([Service].self, forKey: .services)
        defaultMessage = try container.decode(String.self, forKey: .defaultMessage)
        hideEntryPoints = try container.decode(Bool.self, forKey: .hideEntryPoints)
        hasOnboarded = try container.decode(Bool.self, forKey: .hasOnboarded)
        sleep = try container.decodeIfPresent(SleepSchedule.self, forKey: .sleep) ?? SleepSchedule()
        launchServiceID = try container.decodeIfPresent(String.self, forKey: .launchServiceID)
    }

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
        if zoneID == SleepSchedule.zoneID { return SleepSchedule.zoneName }
        return service(id: serviceID)?.zones.first { $0.id == zoneID }?.name ?? zoneID
    }

    /// Whether Sleep Mode keeps a service closed right now.
    func isSleepLocked(serviceID: String, at date: Date = Date()) -> Bool {
        settings.sleep.isLocked(serviceID: serviceID, at: date)
    }

    /// The app to open at launch, if it is set and still on the Apps tab.
    var launchService: Service? {
        guard let id = settings.launchServiceID else { return nil }
        return visibleServices.first { $0.id == id }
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

    func setFilter(_ filterID: String, enabled: Bool, serviceID: String) {
        guard
            let index = settings.services.firstIndex(where: { $0.id == serviceID }),
            let filterIndex = settings.services[index].filters.firstIndex(where: { $0.id == filterID })
        else { return }
        settings.services[index].filters[filterIndex].isEnabled = enabled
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
