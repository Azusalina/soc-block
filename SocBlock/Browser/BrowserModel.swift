import SwiftUI
import UIKit
import WebKit

/// One blocked attempt, shown on the block screen.
struct BlockEvent: Identifiable, Equatable {
    let id = UUID()
    let match: BlockMatch
    let attemptsToday: Int
}

/// Owns the web view for one service and enforces restricted zones.
///
/// Enforcement happens in four places, so a zone stays closed however the page
/// tries to get there:
/// 1. `decidePolicyFor` cancels full page loads into a zone.
/// 2. Key-value observation of `url` catches single-page-app route changes.
/// 3. The in-page guard (`blocker.js`) stops link taps, History API routes and pop-ups.
/// 4. `createWebViewWith` checks links that ask for a new window.
///
/// A model lives on after its app is closed (see `BrowserPool`), so reopening
/// the app returns to the same page, signed in, like a native app.
@MainActor
final class BrowserModel: NSObject, ObservableObject {
    let service: Service
    let webView: WKWebView
    /// The app identity this web view was built with (user agent and bridge).
    let appIdentity: AppIdentity?

    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var currentHost = ""
    /// The page's `theme-color`, used behind the status bar and the app strip.
    @Published private(set) var pageColor: UIColor?
    /// Items the feed filters hid since the app was opened, per kind.
    @Published private(set) var hiddenCounts: [String: Int] = [:]
    @Published var blockEvent: BlockEvent?

    /// Records a blocked attempt and returns today's count for that zone.
    var recordAttempt: ((BlockMatch) -> Int)?

    private var engine: RuleEngine
    private var rewriter: AppLinkRewriter
    private var guardSource: String
    private var lastSafeURL: URL?
    private var lastBlockTime: [String: Date] = [:]
    private var leavingSince: Date?
    private var observations: [NSKeyValueObservation] = []
    private var documentCounts: [String: [String: Int]] = [:]
    private var documentOrder: [String] = []

    /// Private WebKit value `_WKNavigationActionPolicyAllowWithoutTryingAppLink`.
    /// It keeps links inside SocBlock instead of handing them to a native app.
    private static let allowWithoutAppLink =
        WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow

    private static let systemSchemes: Set<String> = ["tel", "telprompt", "sms", "mailto", "facetime", "facetime-audio"]
    private static let inPageSchemes: Set<String> = ["about", "blob", "data", "javascript"]

    init(service: Service, allServices: [Service], hideEntryPoints: Bool, loadsHome: Bool = true) {
        let engine = RuleEngine(services: allServices)
        self.service = service
        self.appIdentity = service.activeAppIdentity
        self.engine = engine
        self.rewriter = AppLinkRewriter(services: allServices)
        self.guardSource = engine.userScriptSource(hideEntryPoints: hideEntryPoints)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.applicationNameForUserAgent = Self.applicationName(for: service.activeAppIdentity)
        if service.activeAppIdentity != nil {
            // Native apps' web views report the phone or tablet, never a desktop.
            configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        }
        configuration.userContentController = WKUserContentController()

        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        configuration.userContentController.add(WeakScriptMessageHandler(self), name: "socblock")
        installUserScripts()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        // Long-press previews are a Safari habit; native apps don't show them.
        webView.allowsLinkPreview = false
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        observe()
        if loadsHome {
            webView.load(URLRequest(url: service.homeURL))
        }
    }

    // MARK: Identity

    /// What WebKit appends to its user agent. Services present Safari's tokens,
    /// so sites don't treat SocBlock as an embedded browser and refuse sign-in.
    /// A service with an app identity presents its native app's tokens instead.
    static func applicationName(for identity: AppIdentity?) -> String {
        let device = UIDevice.current
        let parts = device.systemVersion.split(separator: ".")
        let major = parts.first.map(String.init) ?? "17"
        let minor = parts.count > 1 ? String(parts[1]) : "0"
        guard let identity else {
            return "Version/\(major).\(minor) Mobile/15E148 Safari/604.1"
        }
        let isPad = device.userInterfaceIdiom == .pad
        let language = Locale.preferredLanguages.first ?? "zh-Hans-CN"
        return identity.applicationName(
            model: isPad ? "iPad" : "iPhone",
            device: isPad ? "ipad" : "iphone",
            osVersion: "\(major).\(minor)",
            locale: AppIdentity.localeToken(from: language)
        )
    }

    private func installUserScripts() {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(
            source: guardSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        if let source = Self.bridgeSource(for: appIdentity, hosts: service.hosts) {
            controller.addUserScript(WKUserScript(
                source: source,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
        }
    }

    /// The bundled bridge script of an app identity, told which hosts it may run on.
    static func bridgeSource(for identity: AppIdentity?, hosts: [String]) -> String? {
        guard
            let name = identity?.bridge,
            let url = Bundle.main.url(forResource: name, withExtension: "js"),
            let source = try? String(contentsOf: url, encoding: .utf8)
        else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let json = (try? encoder.encode(hosts)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return "window.__socblockAppHosts = \(json);\n" + source
    }

    // MARK: Controls

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func reload() { webView.reload() }
    func goHome() { webView.load(URLRequest(url: safeHome)) }

    func dismissBlockScreen() {
        blockEvent = nil
    }

    /// Takes in changed settings. When the rules differ, the page reloads with them.
    func apply(services: [Service], hideEntryPoints: Bool) {
        rewriter = AppLinkRewriter(services: services)
        let newEngine = RuleEngine(services: services)
        let source = newEngine.userScriptSource(hideEntryPoints: hideEntryPoints)
        guard source != guardSource else { return }
        engine = newEngine
        guardSource = source
        installUserScripts()
        if let url = webView.url, let match = engine.match(url) {
            block(match, pageEnteredZone: true)
        } else {
            webView.reload()
        }
    }

    /// Called when the app comes to the front.
    func resume() {
        hiddenCounts = [:]
        documentCounts = [:]
        documentOrder = []
        webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
    }

    /// Called when the app is closed or switched away from. The page stays loaded
    /// but nothing keeps playing.
    func suspend() {
        pauseMedia()
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        blockEvent = nil
    }

    var totalHidden: Int {
        hiddenCounts.values.reduce(0, +)
    }

    // MARK: Enforcement

    private var safeHome: URL {
        engine.match(service.homeURL) == nil ? service.homeURL : URL(string: "about:blank")!
    }

    private func observe() {
        var list: [NSKeyValueObservation] = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.urlDidChange() }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshState() }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshState() }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshState() }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshState() }
            }
        ]
        list.append(webView.observe(\.themeColor, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshColor() }
        })
        observations = list
    }

    private func refreshState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        progress = webView.estimatedProgress
        if !webView.isLoading {
            webView.scrollView.refreshControl?.endRefreshing()
        }
    }

    private func refreshColor() {
        guard let color = webView.themeColor, color.cgColor.alpha > 0.5 else {
            pageColor = nil
            return
        }
        pageColor = color
    }

    @objc private func pullToRefresh(_ sender: UIRefreshControl) {
        webView.reload()
        // Some pages never finish loading (live streams); don't spin forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak sender] in
            sender?.endRefreshing()
        }
    }

    private func urlDidChange() {
        refreshState()
        guard let url = webView.url else { return }
        currentHost = url.host ?? ""
        if let match = engine.match(url) {
            block(match, pageEnteredZone: true)
        } else if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            lastSafeURL = url
            leavingSince = nil
        }
    }

    /// Shows the block screen. When the page is already inside the zone, it is
    /// sent back to the last page outside the zone.
    private func block(_ match: BlockMatch, pageEnteredZone: Bool) {
        if pageEnteredZone {
            leaveZone()
        }
        pauseMedia()

        let now = Date()
        // Several layers can report the same attempt; count it once.
        if let last = lastBlockTime[match.zoneID], now.timeIntervalSince(last) < 1.5 {
            return
        }
        lastBlockTime[match.zoneID] = now

        let count = recordAttempt?(match) ?? 1
        blockEvent = BlockEvent(match: match, attemptsToday: count)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func leaveZone() {
        if let since = leavingSince, Date().timeIntervalSince(since) < 2 {
            return
        }
        guard let current = webView.url, engine.match(current) != nil else { return }
        leavingSince = Date()

        if let back = webView.backForwardList.backItem, engine.match(back.url) == nil {
            webView.goBack()
        } else if let safe = lastSafeURL, engine.match(safe) == nil {
            webView.load(URLRequest(url: safe))
        } else {
            webView.load(URLRequest(url: safeHome))
        }
    }

    private func pauseMedia() {
        webView.evaluateJavaScript(
            "document.querySelectorAll('video,audio').forEach(function(m){try{m.pause()}catch(e){}})",
            completionHandler: nil
        )
    }

    fileprivate func handleScriptMessage(_ body: Any) {
        guard let message = body as? [String: Any] else { return }
        let kind = message["kind"] as? String ?? "route"

        if kind == "filtered" {
            guard let document = message["document"] as? String,
                  let counts = message["counts"] as? [String: Any]
            else { return }
            recordFiltered(document: document, counts: counts.compactMapValues { ($0 as? NSNumber)?.intValue })
            return
        }

        guard let zoneID = message["zone"] as? String, let match = engine.match(zoneID: zoneID) else { return }
        block(match, pageEnteredZone: kind == "route")
    }

    /// Adds what one page hid since its last report. Each page counts from zero.
    private func recordFiltered(document: String, counts: [String: Int]) {
        let previous = documentCounts[document] ?? [:]
        var totals = hiddenCounts
        for (kind, count) in counts {
            let delta = count - (previous[kind] ?? 0)
            if delta > 0 {
                totals[kind, default: 0] += delta
            }
        }
        if documentCounts[document] == nil {
            documentOrder.append(document)
            if documentOrder.count > 40 {
                documentCounts[documentOrder.removeFirst()] = nil
            }
        }
        documentCounts[document] = counts
        if totals != hiddenCounts {
            hiddenCounts = totals
        }
    }

    private func openSystemURL(_ url: URL) {
        SystemActions.open(url)
    }
}

// MARK: - WKNavigationDelegate

extension BrowserModel: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true

        if scheme == "http" || scheme == "https" {
            if isMainFrame, let match = engine.match(url) {
                decisionHandler(.cancel)
                block(match, pageEnteredZone: false)
                return
            }
            decisionHandler(isMainFrame ? Self.allowWithoutAppLink : .allow)
            return
        }

        if Self.inPageSchemes.contains(scheme) {
            decisionHandler(.allow)
            return
        }

        decisionHandler(.cancel)

        // An app link the page meant for its native app ("Open in app"): open
        // the same content here. Hidden frames that probe for the app are ignored.
        if let target = rewriter.webURL(for: url) {
            if isMainFrame || navigationAction.navigationType == .linkActivated {
                webView.load(URLRequest(url: target))
            }
            return
        }

        // SMS, calls, FaceTime and mail keep working: hand them to iOS.
        // Other schemes (instagram://, youtube://, itms-apps://) would open a
        // native app or the App Store, so they are dropped.
        if Self.systemSchemes.contains(scheme), navigationAction.navigationType == .linkActivated || isMainFrame {
            openSystemURL(url)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - WKUIDelegate

extension BrowserModel: WKUIDelegate {
    /// Links that ask for a new window open in the same view, still checked.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        let scheme = url.scheme?.lowercased() ?? ""
        if let match = engine.match(url) {
            block(match, pageEnteredZone: false)
        } else if scheme == "http" || scheme == "https" {
            webView.load(URLRequest(url: url))
        } else if let target = rewriter.webURL(for: url) {
            webView.load(URLRequest(url: target))
        } else if Self.systemSchemes.contains(scheme) {
            openSystemURL(url)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        let alert = UIAlertController(title: frame.request.url?.host, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        guard SystemActions.present(alert) else {
            completionHandler()
            return
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let alert = UIAlertController(title: frame.request.url?.host, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        guard SystemActions.present(alert) else {
            completionHandler(false)
            return
        }
    }
}

// MARK: - Script messages

/// Breaks the retain cycle between `WKUserContentController` and the model.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var model: BrowserModel?

    init(_ model: BrowserModel) {
        self.model = model
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let target = model else { return }
        let body = message.body
        Task { @MainActor in
            target.handleScriptMessage(body)
        }
    }
}
