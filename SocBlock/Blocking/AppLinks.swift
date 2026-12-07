import Foundation

extension AppIdentity {
    /// The user-agent tokens with the device's values filled in. WebKit puts them
    /// after its own `Mozilla/5.0 (iPhone; CPU iPhone OS …) AppleWebKit/… (KHTML, like Gecko)`,
    /// which is exactly where the native app's web views put them.
    func applicationName(model: String, device: String, osVersion: String, locale: String) -> String {
        userAgent
            .replacingOccurrences(of: "{model}", with: model)
            .replacingOccurrences(of: "{device}", with: device)
            .replacingOccurrences(of: "{osVersion}", with: osVersion)
            .replacingOccurrences(of: "{locale}", with: locale)
    }

    /// `zh-Hans-CN` becomes `zh-Hans_CN` and `en-US` becomes `en_US`, the form app
    /// user agents use. A language without a region is kept as it is.
    static func localeToken(from language: String) -> String {
        var parts = language.split(separator: "-").map(String.init)
        guard parts.count > 1, let region = parts.last else { return language }
        let isCountry = region.count == 2 && region == region.uppercased()
        let isAreaCode = region.count == 3 && region.allSatisfy(\.isNumber)
        guard isCountry || isAreaCode else { return language }
        parts.removeLast()
        return parts.joined(separator: "-") + "_" + region
    }
}

/// Turns a service's app links (such as `bilibili://video/BV…`) into the matching
/// web page, so "Open in app" buttons open the content inside SocBlock instead
/// of trying to launch a native app.
struct AppLinkRewriter {
    private struct Rule {
        let regex: NSRegularExpression
        let rewrite: SchemeRewrite
    }

    private let rules: [Rule]

    /// Rules from every service whose app identity is switched on.
    init(services: [Service]) {
        rules = services
            .compactMap(\.activeAppIdentity)
            .flatMap(\.schemeRewrites)
            .compactMap { rewrite in
                guard let regex = try? NSRegularExpression(pattern: rewrite.pattern) else { return nil }
                return Rule(regex: regex, rewrite: rewrite)
            }
    }

    var isEmpty: Bool { rules.isEmpty }

    /// The web address for an app link, or `nil` when no rule applies. Only
    /// `http` and `https` results are returned.
    func webURL(for url: URL) -> URL? {
        let text = url.absoluteString
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for rule in rules {
            guard let match = rule.regex.firstMatch(in: text, options: [], range: range) else { continue }
            var candidate: String?
            if let name = rule.rewrite.queryParameter {
                candidate = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?
                    .first { $0.name == name }?
                    .value
            } else if let template = rule.rewrite.template {
                candidate = rule.regex.replacementString(for: match, in: text, offset: 0, template: template)
            }
            guard
                let candidate,
                let result = URL(string: candidate),
                let scheme = result.scheme?.lowercased(), scheme == "http" || scheme == "https",
                result.host != nil
            else { continue }
            return result
        }
        return nil
    }
}
