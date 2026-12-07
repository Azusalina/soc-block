import Combine
import SwiftUI
import UIKit
import WebKit

/// One app, full screen. There is no browser chrome: the site's own navigation
/// does the work, with a slim strip in the page's color above it to go back to
/// SocBlock or open the app menu. Swipe from the left edge to go back and pull
/// down to reload, as in a native app.
struct BrowserScreen: View {
    @ObservedObject var model: BrowserModel
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @EnvironmentObject private var pool: BrowserPool
    @State private var showMenu = false
    @State private var sleepLocked = false

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        let style = StripStyle(model.pageColor)

        VStack(spacing: 0) {
            AppStrip(
                model: model,
                todaySeconds: stats.day(Date()).seconds[model.service.id] ?? 0,
                style: style,
                onClose: { pool.close() },
                onMenu: { showMenu = true }
            )
            WebViewContainer(webView: model.webView)
        }
        .background(style.background.ignoresSafeArea())
        .overlay {
            if sleepLocked {
                SleepLockView(
                    serviceName: model.service.name,
                    reopensAt: settings.settings.sleep.activeWindow(at: Date())?.end,
                    buttonTitle: "Back to SocBlock",
                    onClose: { pool.close() }
                )
                .transition(.opacity)
            } else if let event = model.blockEvent {
                BlockedView(
                    zoneName: event.match.zoneName,
                    serviceName: settings.service(id: event.match.serviceID)?.name ?? model.service.name,
                    message: settings.message(for: event.match.serviceID),
                    attemptsToday: event.attemptsToday,
                    onBack: { model.dismissBlockScreen() }
                )
                .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
        }
        .animation(.easeOut(duration: 0.22), value: model.blockEvent?.id)
        .animation(.easeOut(duration: 0.22), value: sleepLocked)
        .sheet(isPresented: $showMenu) {
            AppMenu(
                model: model,
                onClose: { after { pool.close() } },
                onSwitch: { service in after { pool.open(service) } }
            )
            .environmentObject(settings)
            .environmentObject(stats)
        }
        .onAppear(perform: checkSleep)
        .onReceive(clock) { _ in checkSleep() }
    }

    /// Lets the menu finish closing before the screen changes underneath it.
    private func after(_ action: @escaping @MainActor () -> Void) {
        showMenu = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            action()
        }
    }

    private func checkSleep() {
        let locked = settings.isSleepLocked(serviceID: model.service.id)
        if locked && !sleepLocked {
            model.suspend()
        }
        sleepLocked = locked
    }
}

/// Colors for the strip and the status-bar area, taken from the page.
struct StripStyle {
    let background: Color
    let foreground: Color

    init(_ pageColor: UIColor?) {
        guard let pageColor else {
            background = Color(.systemBackground)
            foreground = .primary
            return
        }
        background = Color(uiColor: pageColor)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        pageColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        foreground = luminance > 0.6 ? Color.black.opacity(0.78) : Color.white.opacity(0.92)
    }
}

/// The slim strip above the page: back to SocBlock, today's time, the menu.
private struct AppStrip: View {
    @ObservedObject var model: BrowserModel
    let todaySeconds: Double
    let style: StripStyle
    let onClose: () -> Void
    let onMenu: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onClose) {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Apps")
                        .font(.subheadline)
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close \(model.service.name)")
            .accessibilityHint("Returns to SocBlock. \(model.service.name) stays where you left it.")

            Spacer(minLength: 4)

            Text(statusLine)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .opacity(0.75)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { model.goHome() }
                .onTapGesture(perform: onMenu)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens the app menu.")

            Spacer(minLength: 4)

            Button(action: onMenu) {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 17, weight: .regular))
                    .frame(width: 46, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("App menu")
        }
        .frame(height: 34)
        .foregroundStyle(style.foreground)
        .background(style.background)
        .overlay(alignment: .bottom) {
            if model.isLoading {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(style.foreground.opacity(0.45))
                        .frame(width: proxy.size.width * max(0.05, model.progress), height: 1.5)
                        .animation(.linear(duration: 0.15), value: model.progress)
                }
                .frame(height: 1.5)
            }
        }
    }

    private var statusLine: String {
        var parts = [model.service.name, "\(Format.duration(todaySeconds)) today"]
        if model.totalHidden > 0 {
            parts.append("\(model.totalHidden) hidden")
        }
        return parts.joined(separator: " · ")
    }
}

/// The app menu: navigation, this app's feed filters, other apps, and the way out.
private struct AppMenu: View {
    @ObservedObject var model: BrowserModel
    let onClose: () -> Void
    let onSwitch: (Service) -> Void

    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let service = settings.service(id: model.service.id) ?? model.service
        let today = stats.day(Date())
        let others = settings.visibleServices.filter { $0.id != service.id }

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ServiceIcon(symbol: service.symbol, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(service.name)
                                .font(.headline)
                            Text(todayLine(today, serviceID: service.id))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }

                Section {
                    Button {
                        model.goHome()
                        dismiss()
                    } label: {
                        Label("Start page", systemImage: "house")
                    }
                    Button {
                        model.reload()
                        dismiss()
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    if let url = model.webView.url {
                        Button {
                            UIPasteboard.general.url = url
                            dismiss()
                        } label: {
                            Label("Copy link", systemImage: "link")
                        }
                    }
                }

                if !service.filters.isEmpty {
                    Section {
                        ForEach(service.filters) { filter in
                            Toggle(isOn: Binding(
                                get: { settings.service(id: service.id)?.filters.first { $0.id == filter.id }?.isEnabled ?? false },
                                set: { enabled in
                                    settings.setFilter(filter.id, enabled: enabled, serviceID: service.id)
                                    model.apply(services: settings.services, hideEntryPoints: settings.settings.hideEntryPoints)
                                }
                            )) {
                                Text(filter.name)
                            }
                        }
                    } header: {
                        Text("Hide in \(service.name)")
                    } footer: {
                        Text(hiddenSummary)
                    }
                }

                if !others.isEmpty {
                    Section("Switch to") {
                        ForEach(others) { other in
                            Button {
                                onSwitch(other)
                            } label: {
                                Label(other.name, systemImage: other.symbol)
                            }
                        }
                    }
                }

                Section {
                    Button(action: onClose) {
                        Label("Back to SocBlock", systemImage: "square.grid.2x2")
                    }
                } footer: {
                    Text("\(service.name) stays where you left it.")
                }
            }
            .foregroundStyle(.primary)
            .navigationTitle(service.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func todayLine(_ today: DayStats, serviceID: String) -> String {
        let time = Format.duration(today.seconds[serviceID] ?? 0)
        let opens = Format.count(today.opens[serviceID] ?? 0, "open", "opens")
        return "\(time) today · \(opens)"
    }

    private var hiddenSummary: String {
        let names = ["ads": ("ad", "ads"), "suggested": ("suggested post", "suggested posts"),
                     "reels": ("reel", "reels"), "prompts": ("open-app prompt", "open-app prompts")]
        let parts = model.hiddenCounts
            .filter { $0.value > 0 }
            .sorted { $0.key < $1.key }
            .map { kind, count -> String in
                let name = names[kind] ?? (kind, kind)
                return Format.count(count, name.0, name.1)
            }
        return parts.isEmpty
            ? "Nothing hidden since you opened the app. Changes reload the page."
            : "Hidden since you opened the app: " + parts.joined(separator: ", ") + "."
    }
}

/// Hosts the model's web view without recreating it.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
