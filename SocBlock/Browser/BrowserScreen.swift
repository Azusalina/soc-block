import SwiftUI
import WebKit

/// Full-screen browser for one service, with a slim native bar and the block screen.
struct BrowserScreen: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: BrowserModel

    init(service: Service, allServices: [Service], hideEntryPoints: Bool) {
        _model = StateObject(wrappedValue: BrowserModel(
            service: service,
            allServices: allServices,
            hideEntryPoints: hideEntryPoints
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            BrowserBar(model: model, onClose: { dismiss() })
            WebViewContainer(webView: model.webView)
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .overlay {
            if let event = model.blockEvent {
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
        .onAppear {
            let store = stats
            model.recordAttempt = { [weak store] match in
                store?.recordAttempt(serviceID: match.serviceID, zoneID: match.zoneID) ?? 1
            }
            stats.beginSession(serviceID: model.service.id)
        }
        .onDisappear {
            stats.endSession()
        }
    }
}

/// The native bar above the page: close, where you are, back, forward, reload.
private struct BrowserBar: View {
    @ObservedObject var model: BrowserModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                BarButton(symbol: "xmark", label: "Close", action: onClose)

                VStack(spacing: 1) {
                    Text(model.service.name)
                        .font(.subheadline.weight(.semibold))
                    Text(model.currentHost.isEmpty ? model.service.displayHost : model.currentHost)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { model.goHome() }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Double-tap to go to the start page")

                BarButton(symbol: "chevron.backward", label: "Back") { model.goBack() }
                    .disabled(!model.canGoBack)
                BarButton(symbol: "chevron.forward", label: "Forward") { model.goForward() }
                    .disabled(!model.canGoForward)
                BarButton(symbol: "arrow.clockwise", label: "Reload") { model.reload() }
            }
            .padding(.horizontal, 8)
            .frame(height: 48)

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color(.separator).opacity(0.6))
                    .frame(height: 0.5)
                if model.isLoading {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(Color.primary.opacity(0.55))
                            .frame(width: proxy.size.width * max(0.05, model.progress), height: 1.5)
                            .animation(.linear(duration: 0.15), value: model.progress)
                    }
                    .frame(height: 1.5)
                }
            }
            .frame(height: 1.5, alignment: .top)
        }
        .background(.bar)
    }
}

private struct BarButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.5))
        .accessibilityLabel(label)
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
