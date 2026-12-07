import UIKit
import WebKit
import XCTest
@testable import SocBlock

/// Bilibili must believe it runs inside its own iOS app, not in a web browser:
/// its pages check the user agent for "BiliApp" and look for the app's
/// JavaScript bridge, `window.biliInject`. These tests check both inside a real
/// WebKit web view configured exactly as SocBlock configures Bilibili.
@MainActor
final class BilibiliAppModeTests: XCTestCase {
    private var bilibili: Service {
        ServiceCatalog.builtIn.first { $0.id == "bilibili" }!
    }

    private var instagram: Service {
        ServiceCatalog.builtIn.first { $0.id == "instagram" }!
    }

    /// A model whose web view shows an empty page at `address`, with SocBlock's
    /// user agent and user scripts, without going to the network.
    private func loadedModel(_ service: Service, address: String) async throws -> BrowserModel {
        let model = BrowserModel(
            service: service,
            allServices: ServiceCatalog.builtIn,
            hideEntryPoints: true,
            loadsHome: false
        )
        // On screen, so WebKit doesn't throttle the page's timers.
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        window.frame = UIScreen.main.bounds
        model.webView.frame = window.bounds
        window.addSubview(model.webView)
        window.isHidden = false
        addTeardownBlock {
            model.webView.removeFromSuperview()
            window.isHidden = true
        }

        let base = try XCTUnwrap(URL(string: address))
        model.webView.loadHTMLString("<!doctype html><html><head><title>t</title></head><body></body></html>", baseURL: base)
        for _ in 0..<100 {
            if model.webView.url?.host == base.host, !model.webView.isLoading {
                break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(model.webView.url?.host, base.host, "the test page loaded")
        return model
    }

    private func evaluate(_ model: BrowserModel, _ script: String) async throws -> String {
        let value: Any? = try await model.webView.evaluateJavaScript(script)
        return try XCTUnwrap(value as? String)
    }

    func testBilibiliUserAgentIsTheAppNotSafari() {
        let name = BrowserModel.applicationName(for: bilibili.activeAppIdentity)
        XCTAssertTrue(name.contains("BiliApp/"))
        XCTAssertTrue(name.contains(UIDevice.current.userInterfaceIdiom == .pad ? "mobi_app/ipad" : "mobi_app/iphone"))
        XCTAssertTrue(name.contains("os/ios"))
        XCTAssertTrue(name.contains("osVer/"))
        XCTAssertFalse(name.contains("Safari"))
        XCTAssertFalse(name.contains("{"), "every placeholder is filled: \(name)")

        let safari = BrowserModel.applicationName(for: instagram.activeAppIdentity)
        XCTAssertTrue(safari.hasSuffix("Safari/604.1"))
        XCTAssertFalse(safari.contains("BiliApp"))
    }

    func testBilibiliWebViewIsConfiguredAsTheApp() {
        let model = BrowserModel(service: bilibili, allServices: ServiceCatalog.builtIn, hideEntryPoints: true, loadsHome: false)
        let configuration = model.webView.configuration
        XCTAssertEqual(configuration.applicationNameForUserAgent, BrowserModel.applicationName(for: bilibili.appIdentity))
        XCTAssertEqual(configuration.defaultWebpagePreferences.preferredContentMode, .mobile)
        let scripts = configuration.userContentController.userScripts.map(\.source)
        XCTAssertTrue(scripts.contains { $0.contains("window.__socblockAppHosts") && $0.contains("biliInject") })
        XCTAssertTrue(scripts.contains { $0.hasPrefix("window.__socblockConfig = ") })
    }

    func testAppModeOffMeansSafari() {
        var service = bilibili
        service.usesAppIdentity = false
        let model = BrowserModel(service: service, allServices: ServiceCatalog.builtIn, hideEntryPoints: true, loadsHome: false)
        XCTAssertNil(model.appIdentity)
        XCTAssertTrue(model.webView.configuration.applicationNameForUserAgent?.hasSuffix("Safari/604.1") ?? false)
        XCTAssertFalse(model.webView.configuration.userContentController.userScripts.contains { $0.source.contains("biliInject") })
    }

    /// The page itself, in WebKit, sees the app: the user agent says BiliApp and
    /// the bridge is where the iOS app puts it.
    func testBilibiliPageSeesTheApp() async throws {
        let model = try await loadedModel(bilibili, address: "https://m.bilibili.com/")
        let result = try await evaluate(model, """
            JSON.stringify({
              app: /BiliApp|BiliComic/i.test(navigator.userAgent),
              mobiApp: /mobi_app\\/(iphone|ipad)/.test(navigator.userAgent),
              safari: /Safari\\//.test(navigator.userAgent),
              bridge: typeof (window.biliInject && window.biliInject.postMessage)
            })
            """)
        XCTAssertEqual(result, #"{"app":true,"mobiApp":true,"safari":false,"bridge":"function"}"#)
    }

    /// A round trip through the bridge, the way Bilibili's js-bridge client calls it.
    func testBilibiliBridgeAnswersLikeTheApp() async throws {
        let model = try await loadedModel(bilibili, address: "https://m.bilibili.com/")
        let value = try await model.webView.callAsyncJavaScript(
            """
            const bridge = window.biliInject;
            window.BiliJsBridge = { biliInject: bridge };
            const ask = (method) => new Promise((resolve) => {
              const id = Math.floor(Math.random() * 1e9);
              bridge.biliCallbackReceived = (callbackId, result) => { if (callbackId === id) resolve(result); };
              bridge.postMessage({ method: method, data: JSON.stringify({ callbackId: id }) });
            });
            const supported = await ask('global.getAllSupport');
            const info = await ask('global.getContainerInfo');
            return JSON.stringify({
              supportsContainer: supported.indexOf('global.getContainerInfo') !== -1,
              supportsNativeRequests: supported.indexOf('net.request') !== -1,
              build: /^\\d+$/.test(info.build),
              platform: info.platform
            });
            """,
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        XCTAssertEqual(
            value as? String,
            #"{"supportsContainer":true,"supportsNativeRequests":false,"build":true,"platform":"ios"}"#
        )
    }

    /// Other services keep looking like Safari and get no Bilibili bridge.
    func testOtherServicesStaySafari() async throws {
        let model = try await loadedModel(instagram, address: "https://www.instagram.com/")
        let result = try await evaluate(model, """
            JSON.stringify({
              app: /BiliApp/i.test(navigator.userAgent),
              safari: /Safari\\/604\\.1$/.test(navigator.userAgent),
              bridge: typeof window.biliInject
            })
            """)
        XCTAssertEqual(result, #"{"app":false,"safari":true,"bridge":"undefined"}"#)
    }
}

final class AppLinkTests: XCTestCase {
    private var services: [Service] { ServiceCatalog.builtIn }

    private func web(_ link: String, _ services: [Service]? = nil) -> String? {
        AppLinkRewriter(services: services ?? self.services).webURL(for: URL(string: link)!)?.absoluteString
    }

    func testBilibiliAppLinksOpenTheirWebPages() {
        XCTAssertEqual(web("bilibili://video/BV1xx411c7mD"), "https://m.bilibili.com/video/BV1xx411c7mD")
        XCTAssertEqual(web("bilibili://video/170001?page=2"), "https://m.bilibili.com/video/av170001")
        XCTAssertEqual(web("bilibili://space/2"), "https://m.bilibili.com/space/2")
        XCTAssertEqual(web("bilibili://opus/detail/9876"), "https://m.bilibili.com/opus/9876")
        XCTAssertEqual(web("bilibili://following/detail/555"), "https://m.bilibili.com/dynamic/555")
        XCTAssertEqual(web("bilibili://pgc/season/ep/321"), "https://m.bilibili.com/bangumi/play/ep321")
        XCTAssertEqual(web("bilibili://live/888"), "https://live.bilibili.com/h5/888")
        XCTAssertEqual(web("bilibili://search?keyword=swift"), "https://m.bilibili.com/search?keyword=swift")
        XCTAssertEqual(web("bilibili://root"), "https://m.bilibili.com/")
        XCTAssertEqual(
            web("bilibili://browser?url=https%3A%2F%2Fwww.bilibili.com%2Fblackboard%2Fx.html"),
            "https://www.bilibili.com/blackboard/x.html"
        )
    }

    func testOnlyWebAddressesComeOut() {
        XCTAssertNil(web("bilibili://browser?url=javascript%3Aalert(1)"))
        XCTAssertNil(web("bilibili://unknown/thing"))
        XCTAssertNil(web("instagram://user?username=x"))
        XCTAssertNil(web("itms-apps://apps.apple.com/app/id1"))
    }

    func testAppModeOffDropsTheLinksAgain() {
        let off = services.map { service -> Service in
            var service = service
            service.usesAppIdentity = false
            return service
        }
        XCTAssertTrue(AppLinkRewriter(services: off).isEmpty)
        XCTAssertNil(web("bilibili://video/BV1xx411c7mD", off))
    }

    func testUserAgentTemplateAndLocale() {
        let identity = AppIdentity(
            name: "the Example app",
            userAgent: "Mobile/15E148 ExampleApp/1 model/{model} mobi_app/{device} osVer/{osVersion} c_locale/{locale}",
            bridge: nil,
            schemeRewrites: []
        )
        XCTAssertEqual(
            identity.applicationName(model: "iPhone", device: "iphone", osVersion: "18.5", locale: "en_US"),
            "Mobile/15E148 ExampleApp/1 model/iPhone mobi_app/iphone osVer/18.5 c_locale/en_US"
        )
        XCTAssertEqual(AppIdentity.localeToken(from: "zh-Hans-CN"), "zh-Hans_CN")
        XCTAssertEqual(AppIdentity.localeToken(from: "en-US"), "en_US")
        XCTAssertEqual(AppIdentity.localeToken(from: "es-419"), "es_419")
        XCTAssertEqual(AppIdentity.localeToken(from: "zh-Hant"), "zh-Hant")
        XCTAssertEqual(AppIdentity.localeToken(from: "ja"), "ja")
    }
}
