import XCTest
@testable import SocBlock

final class RuleEngineTests: XCTestCase {
    private var allZonesOn: [Service] {
        ServiceCatalog.builtIn.map { service in
            var service = service
            service.zones = service.zones.map { zone in
                var zone = zone
                zone.isEnabled = true
                return zone
            }
            return service
        }
    }

    private func zone(_ address: String, _ services: [Service]) -> String? {
        RuleEngine(services: services).match(URL(string: address)!)?.zoneID
    }

    func testCatalogLoads() {
        let ids = ServiceCatalog.builtIn.map(\.id)
        XCTAssertEqual(ids, ["youtube", "instagram", "threads", "facebook", "x", "reddit", "bilibili"])
    }

    func testRestrictedPaths() {
        let services = allZonesOn
        XCTAssertEqual(zone("https://m.youtube.com/shorts/abc", services), "youtube.shorts")
        XCTAssertEqual(zone("https://m.youtube.com/@someone/shorts", services), "youtube.shorts")
        XCTAssertEqual(zone("https://www.instagram.com/reels/", services), "instagram.reels")
        XCTAssertEqual(zone("https://www.instagram.com/reel/C0ffee/", services), "instagram.reels")
        XCTAssertEqual(zone("https://www.instagram.com/someone/reels/", services), "instagram.reels")
        XCTAssertEqual(zone("https://www.instagram.com/explore/", services), "instagram.explore")
        XCTAssertEqual(zone("https://www.threads.net/search?q=x", services), "threads.search")
        XCTAssertEqual(zone("https://m.facebook.com/watch/?v=1", services), "facebook.watch")
        XCTAssertEqual(zone("https://x.com/explore/tabs/trending", services), "x.explore")
        XCTAssertEqual(zone("https://www.reddit.com/r/all/", services), "reddit.popular")
    }

    func testAllowedPaths() {
        let services = allZonesOn
        XCTAssertNil(zone("https://m.youtube.com/watch?v=abc", services))
        XCTAssertNil(zone("https://www.instagram.com/direct/inbox/", services))
        XCTAssertNil(zone("https://www.instagram.com/explore/search/", services))
        XCTAssertNil(zone("https://www.reddit.com/r/allergies/", services))
        XCTAssertNil(zone("https://youtube.com.example.net/shorts/x", services))
        XCTAssertNil(zone("sms:+15550100", services))
        XCTAssertNil(zone("tel:+15550100", services))
        for service in services {
            XCTAssertNil(zone(service.homeURL.absoluteString, services), "\(service.id) home is restricted")
        }
    }

    func testDisabledZonesDoNotBlock() {
        let services = ServiceCatalog.builtIn
        XCTAssertEqual(zone("https://www.instagram.com/reels/", services), "instagram.reels")
        XCTAssertNil(zone("https://www.instagram.com/explore/", services))
    }

    func testZonesApplyAcrossServices() {
        // Restrictions are global: Shorts stays blocked even if YouTube is hidden from Home.
        var services = ServiceCatalog.builtIn
        services[0].isEnabled = false
        XCTAssertEqual(zone("https://m.youtube.com/shorts/abc", services), "youtube.shorts")
    }

    func testUserScriptCarriesConfigAndGuard() {
        let engine = RuleEngine(services: ServiceCatalog.builtIn)
        let withCSS = engine.userScriptSource(hideEntryPoints: true)
        XCTAssertTrue(withCSS.hasPrefix("window.__socblockConfig = {"))
        XCTAssertTrue(withCSS.contains("youtube.shorts"))
        XCTAssertTrue(withCSS.contains("ytm-reel-shelf-renderer"))
        XCTAssertTrue(withCSS.contains("window.__socblock = "))

        let withoutCSS = engine.userScriptSource(hideEntryPoints: false)
        XCTAssertFalse(withoutCSS.contains("ytm-reel-shelf-renderer"))
        XCTAssertTrue(withoutCSS.contains("^/shorts(/|$)"))
    }
}

final class PathPatternTests: XCTestCase {
    private func matches(_ rule: String, _ path: String) -> Bool {
        guard let pattern = PathPattern.regex(fromUserInput: rule),
              let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        else { return false }
        return regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
    }

    func testSegmentRule() {
        XCTAssertTrue(matches("/live", "/live"))
        XCTAssertTrue(matches("/live", "/live/"))
        XCTAssertTrue(matches("/live", "/live/now"))
        XCTAssertFalse(matches("/live", "/lively"))
        XCTAssertTrue(matches("live/", "/live/123"))
    }

    func testPrefixAndWildcard() {
        XCTAssertTrue(matches("/reel*", "/reels/abc"))
        XCTAssertTrue(matches("/reel*", "/reel"))
        XCTAssertTrue(matches("/*/reels", "/someone/reels/"))
        XCTAssertFalse(matches("/*/reels", "/a/b/reels"))
    }

    func testSpecialCharactersAreLiteral() {
        XCTAssertTrue(matches("/a.b", "/a.b"))
        XCTAssertFalse(matches("/a.b", "/axb"))
    }

    func testFullAddressAndRegex() {
        XCTAssertTrue(matches("https://www.youtube.com/feed/trending", "/feed/trending"))
        XCTAssertTrue(matches("regex:^/(live|gaming)", "/gaming/x"))
        XCTAssertNil(PathPattern.regex(fromUserInput: "regex:("))
        XCTAssertNil(PathPattern.regex(fromUserInput: "   "))
    }

    func testRootOnlyBlocksHome() {
        XCTAssertTrue(matches("/", "/"))
        XCTAssertFalse(matches("/", "/anything"))
    }

    func testLinkSelector() {
        XCTAssertEqual(PathPattern.linkSelector(fromUserInput: "/live"), "a[href^=\"/live\"]")
        XCTAssertEqual(PathPattern.linkSelector(fromUserInput: "/reel*"), "a[href^=\"/reel\"]")
        XCTAssertNil(PathPattern.linkSelector(fromUserInput: "/*/reels"))
        XCTAssertNil(PathPattern.linkSelector(fromUserInput: "regex:^/x"))
    }
}

final class CatalogMergeTests: XCTestCase {
    func testMergeKeepsUserChoicesAndCustomEntries() {
        var stored = ServiceCatalog.builtIn
        stored[1].isEnabled = false
        stored[1].blockMessage = "Mine"
        stored[1].zones[0].isEnabled = false
        stored[1].zones[0].pathPatterns = ["^/outdated"]
        stored[1].zones.append(ServiceCatalog.customZone(from: "/stories")!)
        let custom = ServiceCatalog.customService(name: "Example", address: "www.example.com")!
        stored.append(custom)

        let merged = ServiceCatalog.merge(stored: stored)
        let instagram = merged.first { $0.id == "instagram" }!
        XCTAssertFalse(instagram.isEnabled)
        XCTAssertEqual(instagram.blockMessage, "Mine")
        XCTAssertFalse(instagram.zones[0].isEnabled)
        // Built-in definitions win, so app updates can fix patterns.
        XCTAssertEqual(instagram.zones[0].pathPatterns, ServiceCatalog.builtIn[1].zones[0].pathPatterns)
        XCTAssertTrue(instagram.zones.contains { $0.isCustom && $0.name == "/stories" })
        XCTAssertEqual(merged.last?.id, custom.id)
        XCTAssertEqual(merged.last?.hosts, ["example.com"])
    }

    func testMergeAddsNewBuiltInServices() {
        let stored = Array(ServiceCatalog.builtIn.prefix(2))
        let merged = ServiceCatalog.merge(stored: stored)
        XCTAssertEqual(merged.count, ServiceCatalog.builtIn.count)
    }

    func testCustomServiceAddress() {
        XCTAssertEqual(ServiceCatalog.customService(name: "", address: "m.example.org/feed")?.hosts, ["example.org"])
        XCTAssertEqual(ServiceCatalog.customService(name: "", address: "example.org")?.homeURL.absoluteString, "https://example.org")
        XCTAssertNil(ServiceCatalog.customService(name: "", address: "not a url"))
        XCTAssertNil(ServiceCatalog.customService(name: "", address: "localhost"))
    }
}

final class SMSDraftTests: XCTestCase {
    func testParsesRecipientsAndBody() {
        let apple = SMSDraft(url: URL(string: "sms:+15550100&body=Hello%20there")!)
        XCTAssertEqual(apple.recipients, ["+15550100"])
        XCTAssertEqual(apple.body, "Hello there")

        let standard = SMSDraft(url: URL(string: "sms:+15550100,+15550101?body=Hi+you")!)
        XCTAssertEqual(standard.recipients, ["+15550100", "+15550101"])
        XCTAssertEqual(standard.body, "Hi you")

        let bare = SMSDraft(url: URL(string: "sms:")!)
        XCTAssertEqual(bare.recipients, [])
        XCTAssertNil(bare.body)

        let slashes = SMSDraft(url: URL(string: "sms://5550100")!)
        XCTAssertEqual(slashes.recipients, ["5550100"])
    }
}

@MainActor
final class StatsStoreTests: XCTestCase {
    private func makeStore() -> StatsStore {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("stats-\(UUID().uuidString).json")
        return StatsStore(fileURL: url)
    }

    func testSessionTimeAndOpens() {
        let store = makeStore()
        let start = Date()
        store.beginSession(serviceID: "instagram", now: start)
        store.flush(now: start.addingTimeInterval(30))
        store.endSession(now: start.addingTimeInterval(45))
        let day = store.day(start)
        XCTAssertEqual(day.seconds["instagram"] ?? 0, 45, accuracy: 0.001)
        XCTAssertEqual(day.opens["instagram"], 1)
    }

    func testBackgroundTimeIsNotCounted() {
        let store = makeStore()
        let start = Date()
        store.beginSession(serviceID: "youtube", now: start)
        store.setAppActive(false, now: start.addingTimeInterval(10))
        store.setAppActive(true, now: start.addingTimeInterval(1000))
        store.endSession(now: start.addingTimeInterval(1005))
        XCTAssertEqual(store.day(start).seconds["youtube"] ?? 0, 15, accuracy: 0.001)
    }

    func testAttemptsCountPerZone() {
        let store = makeStore()
        XCTAssertEqual(store.recordAttempt(serviceID: "instagram", zoneID: "instagram.reels"), 1)
        XCTAssertEqual(store.recordAttempt(serviceID: "instagram", zoneID: "instagram.reels"), 2)
        XCTAssertEqual(store.recordAttempt(serviceID: "youtube", zoneID: "youtube.shorts"), 1)
        let today = store.day(Date())
        XCTAssertEqual(today.totalAttempts, 3)
        XCTAssertEqual(today.attempts(serviceID: "instagram"), 2)
    }

    func testLastDaysEndsToday() {
        let store = makeStore()
        let days = store.lastDays(7)
        XCTAssertEqual(days.count, 7)
        XCTAssertTrue(Calendar.current.isDateInToday(days.last!))
    }
}
