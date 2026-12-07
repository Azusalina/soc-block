import Foundation

/// A restricted zone that a URL fell into.
struct BlockMatch: Equatable, Hashable {
    let serviceID: String
    let zoneID: String
    let zoneName: String
}

/// Decides which URLs are restricted and prepares the in-page guard script.
///
/// Every enabled zone of every service applies everywhere in the in-app browser,
/// so a Shorts link opened from Instagram is still blocked.
struct RuleEngine {
    private struct Entry {
        let match: BlockMatch
        let hosts: [String]
        let patterns: [String]
        let regexes: [NSRegularExpression]
        let selectors: [String]
    }

    /// A feed filter as the in-page script receives it.
    struct FilterConfig: Encodable, Equatable {
        let id: String
        let kind: String
        let hosts: [String]
        let selectors: [String]
        let item: String
        let patterns: [String]
    }

    private let entries: [Entry]
    let filters: [FilterConfig]

    init(services: [Service]) {
        var entries: [Entry] = []
        var filters: [FilterConfig] = []
        for service in services {
            let hosts = service.hosts.map { $0.lowercased() }
            for zone in service.zones where zone.isEnabled {
                var patterns: [String] = []
                var regexes: [NSRegularExpression] = []
                for pattern in zone.pathPatterns {
                    if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                        patterns.append(pattern)
                        regexes.append(regex)
                    }
                }
                guard !regexes.isEmpty, !hosts.isEmpty else { continue }
                entries.append(Entry(
                    match: BlockMatch(serviceID: service.id, zoneID: zone.id, zoneName: zone.name),
                    hosts: hosts,
                    patterns: patterns,
                    regexes: regexes,
                    selectors: zone.hideSelectors
                ))
            }
            for filter in service.filters where filter.isEnabled && !hosts.isEmpty {
                // Keep only expressions both engines accept, as with zone patterns.
                let patterns = filter.textPatterns.filter {
                    (try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])) != nil
                }
                let item = patterns.isEmpty ? "" : filter.itemSelector
                guard !filter.selectors.isEmpty || !item.isEmpty else { continue }
                filters.append(FilterConfig(
                    id: filter.id,
                    kind: filter.kind,
                    hosts: hosts,
                    selectors: filter.selectors,
                    item: item,
                    patterns: item.isEmpty ? [] : patterns
                ))
            }
        }
        self.entries = entries
        self.filters = filters
    }

    var isEmpty: Bool { entries.isEmpty }

    static func host(_ host: String, matches domains: [String]) -> Bool {
        let host = host.lowercased()
        return domains.contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
    }

    func match(_ url: URL) -> BlockMatch? {
        guard
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host
        else { return nil }

        var path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path ?? url.path
        if path.isEmpty { path = "/" }
        let range = NSRange(path.startIndex..<path.endIndex, in: path)

        for entry in entries where Self.host(host, matches: entry.hosts) {
            for regex in entry.regexes where regex.firstMatch(in: path, options: [], range: range) != nil {
                return entry.match
            }
        }
        return nil
    }

    func match(zoneID: String) -> BlockMatch? {
        entries.first { $0.match.zoneID == zoneID }?.match
    }

    /// The configuration object plus the guard script, ready for a `WKUserScript`.
    func userScriptSource(hideEntryPoints: Bool) -> String {
        struct ZoneConfig: Encodable {
            let id: String
            let hosts: [String]
            let patterns: [String]
            let selectors: [String]
        }
        struct Config: Encodable {
            let zones: [ZoneConfig]
            let filters: [FilterConfig]
        }

        let config = Config(
            zones: entries.map {
                ZoneConfig(
                    id: $0.match.zoneID,
                    hosts: $0.hosts,
                    patterns: $0.patterns,
                    selectors: hideEntryPoints ? $0.selectors : []
                )
            },
            filters: filters
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let json = (try? encoder.encode(config)).flatMap { String(data: $0, encoding: .utf8) }
            ?? "{\"zones\":[],\"filters\":[]}"
        return "window.__socblockConfig = \(json);\n" + Self.guardScript
    }

    static let guardScript: String = {
        guard
            let url = Bundle.main.url(forResource: "blocker", withExtension: "js"),
            let source = try? String(contentsOf: url, encoding: .utf8)
        else {
            assertionFailure("blocker.js is missing")
            return ""
        }
        return source
    }()
}
