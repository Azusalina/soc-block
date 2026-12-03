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
@MainActor
final class BrowserModel: NSObject, ObservableObject {
    let service: Service
    let webView: WKWebView

    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var currentHost = ""
    @Published var blockEvent: BlockEvent?

    /// Records a blocked attempt and returns today's count for that zone.
    var recordAttempt: ((BlockMatch) -> Int)?

    private let engine: RuleEngine
    private var lastSafeURL: URL?
    private var lastBlockTime: [String: Date] = [:]
    private var leavingSince: Date?
    private var observations: [NSKeyValueObservation] = []

    /// Private WebKit value `_WKNavigationActionPolicyAllowWithoutTryingAppLink`.
    /// It keeps links inside SocBlock instead of handing them to the hidden native app.
    private static let allowWithoutAppLink =
        WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow

    private static let systemSchemes: Set<String> = ["tel", "telprompt", "sms", "mailto", "facetime", "facetime-audio"]
    private static let inPageSchemes: Set<String> = ["about", "blob", "data", "javascript"]

    init(service: Service, allServices: [Service], hideEntryPoints: Bool) {
        self.service = service
        self.engine = RuleEngine(services: allServices)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.applicationNameForUserAgent = Self.safariApplicationName
        let contentController = WKUserContentController()
        configuration.userContentController = contentController

        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        contentController.add(WeakScriptMessageHandler(self), name: "socblock")
        contentController.addUserScript(WKUserScript(
            source: engine.userScriptSource(hideEntryPoints: hideEntryPoints),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }

        observe()
        webView.load(URLRequest(url: service.homeURL))
    }

    /// Sites treat WebKit without a Safari token as an embedded browser and may
    /// refuse sign-in, so present the same tokens Safari sends.
    private static var safariApplicationName: String {
        let parts = UIDevice.current.systemVersion.split(separator: ".")
        let major = parts.first.map(String.init) ?? "17"
        let minor = parts.count > 1 ? String(parts[1]) : "0"
        return "Version/\(major).\(minor) Mobile/15E148 Safari/604.1"
    }

    // MARK: Controls

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func reload() { webView.reload() }
    func goHome() { webView.load(URLRequest(url: safeHome)) }

    func dismissBlockScreen() {
        blockEvent = nil
    }

    // MARK: Enforcement

    private var safeHome: URL {
        engine.match(service.homeURL) == nil ? service.homeURL : URL(string: "about:blank")!
    }

    private func observe() {
        observations = [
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
    }

    private func refreshState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        progress = webView.estimatedProgress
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
        guard
            let message = body as? [String: Any],
            let zoneID = message["zone"] as? String,
            let match = engine.match(zoneID: zoneID)
        else { return }
        let kind = message["kind"] as? String ?? "route"
        block(match, pageEnteredZone: kind == "route")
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

        if scheme == "http" || scheme == "https" {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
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
        // SMS, calls, FaceTime and mail keep working: hand them to iOS.
        // Other schemes (instagram://, youtube://, itms-apps://) would open the
        // native app or the App Store, so they are dropped.
        if Self.systemSchemes.contains(scheme), navigationAction.navigationType == .linkActivated || navigationAction.targetFrame?.isMainFrame != false {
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
