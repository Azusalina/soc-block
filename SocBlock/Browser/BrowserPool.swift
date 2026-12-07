import SwiftUI
import UIKit

/// Keeps recently used apps loaded, so opening one again returns to where you
/// left it, the way switching between native apps does. Also decides which app
/// is on screen and keeps the statistics session in step with it.
@MainActor
final class BrowserPool: ObservableObject {
    /// The app on screen, if any.
    @Published private(set) var current: BrowserModel?
    /// An open refused by Sleep Mode, shown on the Apps tab.
    @Published var sleepRefusal: Service?

    /// Apps kept loaded, most recent last. Three keeps memory modest.
    static let capacity = 3

    private let settings: SettingsStore
    private let stats: StatsStore
    private var models: [String: BrowserModel] = [:]
    private var order: [String] = []
    /// The pool lives as long as the app, so this observer is never removed.
    private var memoryWarning: NSObjectProtocol?

    init(settings: SettingsStore, stats: StatsStore) {
        self.settings = settings
        self.stats = stats
        memoryWarning = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.releaseBackground() }
        }
    }

    var isPresenting: Bool { current != nil }

    /// Opens an app, or brings it back where it was. Sleep Mode can refuse.
    func open(_ requested: Service) {
        let service = settings.service(id: requested.id) ?? requested
        if settings.isSleepLocked(serviceID: service.id) {
            stats.recordAttempt(serviceID: service.id, zoneID: SleepSchedule.zoneID)
            current?.suspend()
            if current != nil {
                stats.endSession()
            }
            current = nil
            sleepRefusal = service
            return
        }

        if let previous = current, previous.service.id != service.id {
            previous.suspend()
        }

        let model = model(for: service)
        model.resume()
        touch(service.id)
        stats.beginSession(serviceID: service.id)
        current = model
    }

    /// Opens an app by its ID, if it is on the Apps tab.
    func open(serviceID: String) {
        guard let service = settings.visibleServices.first(where: { $0.id == serviceID }) else { return }
        open(service)
    }

    /// Back to SocBlock. The app stays loaded for next time.
    func close() {
        guard let model = current else { return }
        model.suspend()
        stats.endSession()
        current = nil
    }

    /// Forgets every loaded app, for example after signing out of all websites.
    func reset() {
        close()
        models = [:]
        order = []
    }

    private func model(for service: Service) -> BrowserModel {
        if let existing = models[service.id], existing.appIdentity == service.activeAppIdentity {
            existing.apply(services: settings.services, hideEntryPoints: settings.settings.hideEntryPoints)
            return existing
        }
        let model = BrowserModel(
            service: service,
            allServices: settings.services,
            hideEntryPoints: settings.settings.hideEntryPoints
        )
        let store = stats
        model.recordAttempt = { [weak store] match in
            store?.recordAttempt(serviceID: match.serviceID, zoneID: match.zoneID) ?? 1
        }
        models[service.id] = model
        return model
    }

    private func touch(_ id: String) {
        order.removeAll { $0 == id }
        order.append(id)
        // Drop apps that were removed, then the least recently used.
        let known = Set(settings.services.map(\.id))
        for stale in order where !known.contains(stale) {
            models[stale] = nil
        }
        order.removeAll { !known.contains($0) }
        while order.count > Self.capacity {
            let oldest = order.removeFirst()
            models[oldest] = nil
        }
    }

    private func releaseBackground() {
        let keep = current?.service.id
        for id in order where id != keep {
            models[id] = nil
        }
        order = keep.map { [$0] } ?? []
    }
}
