import XCTest
@testable import SocBlock

final class SleepScheduleTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 2026-12-07 is a Monday (weekday 2).
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private var schedule: SleepSchedule {
        var schedule = SleepSchedule()
        schedule.isEnabled = true
        return schedule
    }

    func testWindowRunsFromWindDownToMorning() {
        let sleep = schedule // 23:00–07:00, 30 min each side, every night
        XCTAssertNil(sleep.activeWindow(at: date(7, 22, 29), calendar: calendar))
        XCTAssertNotNil(sleep.activeWindow(at: date(7, 22, 30), calendar: calendar))
        XCTAssertNotNil(sleep.activeWindow(at: date(8, 3), calendar: calendar))
        XCTAssertNotNil(sleep.activeWindow(at: date(8, 7, 29), calendar: calendar))
        XCTAssertNil(sleep.activeWindow(at: date(8, 7, 30), calendar: calendar))

        let window = sleep.activeWindow(at: date(8, 3), calendar: calendar)
        XCTAssertEqual(window?.start, date(7, 22, 30))
        XCTAssertEqual(window?.bedtime, date(7, 23))
        XCTAssertEqual(window?.wake, date(8, 7))
        XCTAssertEqual(window?.end, date(8, 7, 30))
    }

    func testANightBelongsToItsEvening() {
        var sleep = schedule
        sleep.nights = [2] // Monday night only
        XCTAssertTrue(sleep.isLocked(serviceID: "x", at: date(7, 23, 30), calendar: calendar))
        XCTAssertTrue(sleep.isLocked(serviceID: "x", at: date(8, 6), calendar: calendar), "Tuesday morning ends Monday's night")
        XCTAssertFalse(sleep.isLocked(serviceID: "x", at: date(8, 23, 30), calendar: calendar), "Tuesday night is off")
        XCTAssertFalse(sleep.isLocked(serviceID: "x", at: date(6, 23, 30), calendar: calendar), "Sunday night is off")
    }

    func testBedtimeAfterMidnight() {
        var sleep = schedule
        sleep.bedtimeMinutes = 60 // 01:00
        sleep.wakeMinutes = 9 * 60
        sleep.windDownMinutes = 0
        sleep.morningMinutes = 0
        sleep.nights = [2]
        XCTAssertFalse(sleep.isLocked(serviceID: "x", at: date(7, 23, 30), calendar: calendar))
        XCTAssertFalse(sleep.isLocked(serviceID: "x", at: date(7, 0, 30), calendar: calendar), "early Monday is Sunday's night")
        XCTAssertTrue(sleep.isLocked(serviceID: "x", at: date(8, 1, 30), calendar: calendar))
        XCTAssertFalse(sleep.isLocked(serviceID: "x", at: date(8, 9), calendar: calendar))
    }

    func testExemptAppsAndSwitchingOff() {
        var sleep = schedule
        sleep.exemptServiceIDs = ["bilibili"]
        XCTAssertTrue(sleep.isLocked(serviceID: "x", at: date(8, 2), calendar: calendar))
        XCTAssertFalse(sleep.isLocked(serviceID: "bilibili", at: date(8, 2), calendar: calendar))

        sleep.isEnabled = false
        XCTAssertFalse(sleep.isLocked(serviceID: "x", at: date(8, 2), calendar: calendar))
        XCTAssertNil(sleep.nextWindow(after: date(8, 2), calendar: calendar))
    }

    func testNextWindow() {
        var sleep = schedule
        XCTAssertEqual(sleep.nextWindow(after: date(7, 12), calendar: calendar)?.start, date(7, 22, 30))
        XCTAssertEqual(sleep.nextWindow(after: date(7, 23), calendar: calendar)?.start, date(8, 22, 30))
        sleep.nights = [2]
        XCTAssertEqual(sleep.nextWindow(after: date(8, 12), calendar: calendar)?.start, date(14, 22, 30))
        sleep.nights = []
        XCTAssertNil(sleep.nextWindow(after: date(8, 12), calendar: calendar))
    }

    func testDecodingFillsInMissingFields() throws {
        let decoded = try JSONDecoder().decode(SleepSchedule.self, from: Data(#"{"isEnabled":true,"wakeMinutes":480}"#.utf8))
        var expected = SleepSchedule()
        expected.isEnabled = true
        expected.wakeMinutes = 480
        XCTAssertEqual(decoded, expected)

        let roundTrip = try JSONDecoder().decode(SleepSchedule.self, from: JSONEncoder().encode(expected))
        XCTAssertEqual(roundTrip, expected)
    }
}

final class SettingsMigrationTests: XCTestCase {
    /// Settings as 1.0 saved them: six services, no feed filters, no app identity,
    /// no Sleep Mode and no launch app.
    private func version1JSON() throws -> Data {
        let current = try JSONEncoder().encode(AppSettings.initial)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: current) as? [String: Any])
        object.removeValue(forKey: "sleep")
        object.removeValue(forKey: "launchServiceID")
        let services = try XCTUnwrap(object["services"] as? [[String: Any]])
        object["services"] = services
            .filter { ($0["id"] as? String) != "bilibili" }
            .map { service -> [String: Any] in
                var service = service
                service.removeValue(forKey: "filters")
                service.removeValue(forKey: "appIdentity")
                service.removeValue(forKey: "usesAppIdentity")
                return service
            }
        return try JSONSerialization.data(withJSONObject: object)
    }

    func testVersion1SettingsStillOpen() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: version1JSON())
        XCTAssertEqual(decoded.services.count, 6)
        XCTAssertEqual(decoded.sleep, SleepSchedule())
        XCTAssertNil(decoded.launchServiceID)
        XCTAssertTrue(decoded.services.allSatisfy { $0.filters.isEmpty && $0.appIdentity == nil && $0.usesAppIdentity })

        // Merging with the catalog brings in Bilibili and the feed filters.
        let merged = ServiceCatalog.merge(stored: decoded.services)
        XCTAssertEqual(Set(merged.map(\.id)), Set(ServiceCatalog.builtIn.map(\.id)))
        XCTAssertNotNil(merged.first { $0.id == "bilibili" }?.activeAppIdentity)
        XCTAssertFalse(merged.first { $0.id == "instagram" }?.filters.isEmpty ?? true)
    }

    func testCurrentSettingsRoundTrip() throws {
        var settings = AppSettings.initial
        settings.sleep.isEnabled = true
        settings.sleep.exemptServiceIDs = ["x"]
        settings.launchServiceID = "bilibili"
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.sleep, settings.sleep)
        XCTAssertEqual(decoded.launchServiceID, "bilibili")
        XCTAssertEqual(decoded.services, settings.services)
    }

    func testMergeKeepsFilterChoicesAndAppMode() {
        var stored = ServiceCatalog.builtIn
        let instagram = stored.firstIndex { $0.id == "instagram" }!
        let bilibili = stored.firstIndex { $0.id == "bilibili" }!
        stored[instagram].filters[0].isEnabled = false
        stored[instagram].filters[0].selectors = ["outdated"]
        stored[bilibili].usesAppIdentity = false
        stored[bilibili].appIdentity = nil

        let merged = ServiceCatalog.merge(stored: stored)
        let mergedInstagram = merged.first { $0.id == "instagram" }!
        XCTAssertFalse(mergedInstagram.filters[0].isEnabled)
        // Definitions come from the catalog, so updates can fix selectors.
        XCTAssertEqual(mergedInstagram.filters[0].selectors, ServiceCatalog.builtIn[instagram].filters[0].selectors)

        let mergedBilibili = merged.first { $0.id == "bilibili" }!
        XCTAssertFalse(mergedBilibili.usesAppIdentity)
        XCTAssertNotNil(mergedBilibili.appIdentity, "the identity itself comes from the catalog")
        XCTAssertNil(mergedBilibili.activeAppIdentity)
    }
}

final class FeedFilterConfigTests: XCTestCase {
    func testEnabledFiltersReachThePage() {
        let engine = RuleEngine(services: ServiceCatalog.builtIn)
        let ids = engine.filters.map(\.id)
        XCTAssertTrue(ids.contains("instagram.ads"))
        XCTAssertTrue(ids.contains("bilibili.prompts"))
        let source = engine.userScriptSource(hideEntryPoints: true)
        XCTAssertTrue(source.contains(#""filters":["#))
        XCTAssertTrue(source.contains("instagram.ads"))
    }

    func testSwitchedOffAndBrokenFiltersStayOut() {
        var services = ServiceCatalog.builtIn
        let instagram = services.firstIndex { $0.id == "instagram" }!
        let adsIndex = services[instagram].filters.firstIndex { $0.id == "instagram.ads" }!
        services[instagram].filters[adsIndex].isEnabled = false
        services[instagram].filters.append(FeedFilter(
            id: "instagram.broken",
            name: "Broken",
            detail: "",
            kind: "ads",
            selectors: [],
            itemSelector: "article",
            textPatterns: ["(unclosed"],
            isEnabled: true
        ))
        let ids = RuleEngine(services: services).filters.map(\.id)
        XCTAssertFalse(ids.contains("instagram.ads"))
        XCTAssertFalse(ids.contains("instagram.broken"))
        XCTAssertTrue(ids.contains("instagram.suggested"))
    }

    func testSettingsStoreSwitchesFilters() async {
        await MainActor.run {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("settings-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: url) }
            let store = SettingsStore(fileURL: url)
            store.setFilter("instagram.ads", enabled: false, serviceID: "instagram")
            XCTAssertEqual(store.service(id: "instagram")?.filters.first { $0.id == "instagram.ads" }?.isEnabled, false)

            store.setVisible(false, serviceID: "x")
            store.setVisible(false, serviceID: "reddit")
            XCTAssertFalse(store.visibleServices.contains { $0.id == "x" || $0.id == "reddit" })

            store.settings.launchServiceID = "x"
            XCTAssertNil(store.launchService, "a hidden app doesn't open at launch")
            store.settings.launchServiceID = "bilibili"
            XCTAssertEqual(store.launchService?.id, "bilibili")

            let reopened = SettingsStore(fileURL: url)
            XCTAssertFalse(reopened.visibleServices.contains { $0.id == "x" })
            XCTAssertEqual(reopened.service(id: "instagram")?.filters.first { $0.id == "instagram.ads" }?.isEnabled, false)
        }
    }
}
