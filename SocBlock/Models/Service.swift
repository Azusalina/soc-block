import Foundation

/// A part of a service that SocBlock keeps the user out of, such as Reels or Shorts.
struct RestrictedZone: Identifiable, Codable, Hashable {
    /// Unique across all services, for example `instagram.reels`. Custom zones use a UUID.
    var id: String
    var name: String
    var detail: String
    /// Regular expressions matched (case-insensitively) against the URL path.
    var pathPatterns: [String]
    /// CSS selectors for buttons and shelves that lead into the zone. Hidden when
    /// "Hide entry points" is on.
    var hideSelectors: [String]
    var isEnabled: Bool
    var isCustom: Bool
}

/// Something SocBlock hides from a feed, such as ads or suggested posts. Unlike a
/// zone it is not a place you can try to enter, so it is hidden without a block screen.
struct FeedFilter: Identifiable, Codable, Hashable {
    /// Unique across all services, for example `instagram.ads`.
    var id: String
    var name: String
    var detail: String
    /// `ads`, `suggested`, `reels` or `prompts`. Counted per kind while an app is open.
    var kind: String
    /// CSS selectors hidden outright.
    var selectors: [String]
    /// CSS selector for feed items (posts) checked against `textPatterns`. Empty for none.
    var itemSelector: String
    /// Regular expressions tested against each of an item's first lines of visible text.
    var textPatterns: [String]
    var isEnabled: Bool
}

/// Rewrites one kind of app link (such as `bilibili://video/…`) to its web page.
struct SchemeRewrite: Codable, Hashable {
    /// Regular expression matched against the whole link.
    var pattern: String
    /// The web address, with `$1`… standing for the pattern's groups.
    var template: String?
    /// Instead of a template: the query item that already holds the web address.
    var queryParameter: String?
}

/// How a service is told that it runs inside its own native app instead of a web
/// browser: the app's user-agent tokens, its JavaScript bridge and its app links.
struct AppIdentity: Codable, Hashable {
    /// For the interface, for example "the Bilibili app".
    var name: String
    /// Appended to WebKit's own user agent (it replaces the default `Mobile/15E148`).
    /// `{model}`, `{device}`, `{osVersion}` and `{locale}` are filled in on the device.
    var userAgent: String
    /// Name of a bundled script (without `.js`) that provides the app's JavaScript bridge.
    var bridge: String?
    var schemeRewrites: [SchemeRewrite]
}

/// A website-backed app the user opens inside SocBlock.
struct Service: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    /// SF Symbol name. Brand logos are deliberately not used.
    var symbol: String
    var homeURL: URL
    /// Registrable domains; subdomains match too (`youtube.com` covers `m.youtube.com`).
    var hosts: [String]
    var zones: [RestrictedZone]
    var filters: [FeedFilter] = []
    /// Shown on the block screen for this service. Empty means "use the default message".
    var blockMessage: String
    /// Shown on the Home screen.
    var isEnabled: Bool
    var isCustom: Bool
    /// Built-in only: presents the service's own app identity (see `AppIdentity`).
    var appIdentity: AppIdentity?
    /// The user's choice to use `appIdentity` ("App mode").
    var usesAppIdentity: Bool = true

    init(
        id: String,
        name: String,
        symbol: String,
        homeURL: URL,
        hosts: [String],
        zones: [RestrictedZone],
        filters: [FeedFilter] = [],
        blockMessage: String,
        isEnabled: Bool,
        isCustom: Bool,
        appIdentity: AppIdentity? = nil,
        usesAppIdentity: Bool = true
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.homeURL = homeURL
        self.hosts = hosts
        self.zones = zones
        self.filters = filters
        self.blockMessage = blockMessage
        self.isEnabled = isEnabled
        self.isCustom = isCustom
        self.appIdentity = appIdentity
        self.usesAppIdentity = usesAppIdentity
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, homeURL, hosts, zones, filters, blockMessage, isEnabled, isCustom
        case appIdentity, usesAppIdentity
    }

    /// Settings saved by 1.x have no filters or app identity; they still decode.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        symbol = try container.decode(String.self, forKey: .symbol)
        homeURL = try container.decode(URL.self, forKey: .homeURL)
        hosts = try container.decode([String].self, forKey: .hosts)
        zones = try container.decode([RestrictedZone].self, forKey: .zones)
        filters = try container.decodeIfPresent([FeedFilter].self, forKey: .filters) ?? []
        blockMessage = try container.decode(String.self, forKey: .blockMessage)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        isCustom = try container.decode(Bool.self, forKey: .isCustom)
        appIdentity = try container.decodeIfPresent(AppIdentity.self, forKey: .appIdentity)
        usesAppIdentity = try container.decodeIfPresent(Bool.self, forKey: .usesAppIdentity) ?? true
    }

    var displayHost: String {
        hosts.first ?? homeURL.host ?? homeURL.absoluteString
    }

    var enabledZoneCount: Int {
        zones.filter(\.isEnabled).count
    }

    /// The identity in effect: present and switched on.
    var activeAppIdentity: AppIdentity? {
        usesAppIdentity ? appIdentity : nil
    }
}

enum ServiceCatalog {
    static let defaultMessage = "This part is off-limits. You chose that for a reason."

    /// Built-in services, read from `catalog.json` (shared with the JavaScript tests).
    static let builtIn: [Service] = {
        guard
            let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let services = try? JSONDecoder().decode([Service].self, from: data)
        else {
            assertionFailure("catalog.json is missing or invalid")
            return []
        }
        return services
    }()

    /// Combines stored user choices with the current built-in definitions, so an
    /// app update can improve URL patterns and selectors without losing settings.
    static func merge(stored: [Service], builtIn: [Service] = ServiceCatalog.builtIn) -> [Service] {
        var result: [Service] = []

        for base in builtIn {
            guard let saved = stored.first(where: { $0.id == base.id }) else {
                result.append(base)
                continue
            }
            var merged = base
            merged.isEnabled = saved.isEnabled
            merged.blockMessage = saved.blockMessage
            merged.usesAppIdentity = saved.usesAppIdentity
            merged.zones = base.zones.map { zone in
                var zone = zone
                if let savedZone = saved.zones.first(where: { $0.id == zone.id }) {
                    zone.isEnabled = savedZone.isEnabled
                }
                return zone
            } + saved.zones.filter(\.isCustom)
            merged.filters = base.filters.map { filter in
                var filter = filter
                if let savedFilter = saved.filters.first(where: { $0.id == filter.id }) {
                    filter.isEnabled = savedFilter.isEnabled
                }
                return filter
            }
            result.append(merged)
        }

        let builtInIDs = Set(builtIn.map(\.id))
        result += stored.filter { $0.isCustom && !builtInIDs.contains($0.id) }

        // Keep the user's ordering; services new to the user keep catalog order at the end.
        let order = stored.map(\.id)
        return result.enumerated()
            .sorted { lhs, rhs in
                let left = (order.firstIndex(of: lhs.element.id) ?? Int.max, lhs.offset)
                let right = (order.firstIndex(of: rhs.element.id) ?? Int.max, rhs.offset)
                return left < right
            }
            .map(\.element)
    }

    /// Builds a custom service from a name and an address the user typed.
    static func customService(name: String, address: String) -> Service? {
        guard let url = normalizedURL(from: address), let host = url.host?.lowercased() else {
            return nil
        }
        var domain = host
        for prefix in ["www.", "m.", "mobile."] where domain.hasPrefix(prefix) {
            domain.removeFirst(prefix.count)
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Service(
            id: "custom.\(UUID().uuidString)",
            name: trimmedName.isEmpty ? domain : trimmedName,
            symbol: "globe",
            homeURL: url,
            hosts: [domain],
            zones: [],
            blockMessage: "",
            isEnabled: true,
            isCustom: true
        )
    }

    static func normalizedURL(from address: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), let host = url.host, host.contains(".") else {
            return nil
        }
        return url
    }

    /// Builds a custom zone from a path the user typed.
    static func customZone(from input: String) -> RestrictedZone? {
        guard let pattern = PathPattern.regex(fromUserInput: input) else { return nil }
        let label = PathPattern.displayPath(fromUserInput: input) ?? input
        return RestrictedZone(
            id: "custom.\(UUID().uuidString)",
            name: label,
            detail: "Custom rule",
            pathPatterns: [pattern],
            hideSelectors: PathPattern.linkSelector(fromUserInput: input).map { [$0] } ?? [],
            isEnabled: true,
            isCustom: true
        )
    }
}

/// Turns the short path rules users type into regular expressions.
///
/// - `/shorts` blocks `/shorts` and everything under it, but not `/shortsale`.
/// - `/reel*` blocks every path that starts with `/reel`.
/// - `*` inside a path matches one path segment: `/*/reels` blocks `/anyone/reels`.
/// - `regex:^/live` uses the expression as written.
/// - A full address is accepted; only its path is used.
enum PathPattern {
    static func regex(fromUserInput raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.lowercased().hasPrefix("regex:") {
            let expression = String(text.dropFirst("regex:".count))
                .trimmingCharacters(in: .whitespaces)
            guard !expression.isEmpty,
                  (try? NSRegularExpression(pattern: expression)) != nil
            else { return nil }
            return expression
        }

        guard var path = displayPath(fromUserInput: text) else { return nil }
        if path == "/" { return "^/$" }

        let isPrefix = path.hasSuffix("*")
        if isPrefix { path.removeLast() }
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }

        let body = path
            .split(separator: "*", omittingEmptySubsequences: false)
            .map { escape(String($0)) }
            .joined(separator: "[^/]*")
        return isPrefix ? "^" + body : "^" + body + "(/|$)"
    }

    /// The path part of the input, starting with `/`, without query or fragment.
    static func displayPath(fromUserInput raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.lowercased().hasPrefix("regex:") { return text }
        if let url = URL(string: text), let scheme = url.scheme, scheme.hasPrefix("http") {
            text = url.path.isEmpty ? "/" : url.path
        }
        if let cut = text.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            text = String(text[..<cut])
        }
        if !text.hasPrefix("/") { text = "/" + text }
        return text
    }

    /// A CSS selector for links that start with the literal part of the rule.
    static func linkSelector(fromUserInput raw: String) -> String? {
        guard let path = displayPath(fromUserInput: raw), !path.lowercased().hasPrefix("regex:") else {
            return nil
        }
        let literal = String(path.prefix { $0 != "*" })
        guard literal.count > 1 else { return nil }
        let quoted = literal
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "a[href^=\"\(quoted)\"]"
    }

    private static func escape(_ text: String) -> String {
        let special = Set("\\^$.|?*+()[]{}")
        var output = ""
        for character in text {
            if special.contains(character) { output.append("\\") }
            output.append(character)
        }
        return output
    }
}
