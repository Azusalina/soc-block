import SwiftUI

@main
struct SocBlockApp: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var stats: StatsStore
    @StateObject private var pool: BrowserPool
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let settings = SettingsStore()
        let stats = StatsStore()
        _settings = StateObject(wrappedValue: settings)
        _stats = StateObject(wrappedValue: stats)
        _pool = StateObject(wrappedValue: BrowserPool(settings: settings, stats: stats))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(stats)
                .environmentObject(pool)
        }
        .onChange(of: scenePhase) { phase in
            stats.setAppActive(phase == .active)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @EnvironmentObject private var pool: BrowserPool
    @State private var didLaunch = false

    var body: some View {
        ZStack {
            TabView {
                HomeView()
                    .tabItem { Label("Apps", systemImage: "square.grid.2x2") }
                StatsView()
                    .tabItem { Label("Stats", systemImage: "chart.bar") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .fullScreenCover(isPresented: showOnboarding) {
                OnboardingView()
                    .environmentObject(settings)
            }
        }
        .fullScreenCover(isPresented: showApp) {
            if let model = pool.current {
                BrowserScreen(model: model)
                    // A different app gets a fresh screen around its own web view.
                    .id(model.service.id)
                    .environmentObject(settings)
                    .environmentObject(stats)
                    .environmentObject(pool)
            }
        }
        .overlay {
            if let refused = pool.sleepRefusal {
                SleepLockView(
                    serviceName: refused.name,
                    reopensAt: settings.settings.sleep.activeWindow(at: Date())?.end,
                    buttonTitle: "OK",
                    onClose: { pool.sleepRefusal = nil }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: pool.sleepRefusal?.id)
        .task {
            guard !didLaunch else { return }
            didLaunch = true
            if settings.settings.hasOnboarded, let service = settings.launchService {
                pool.open(service)
            }
        }
        .onOpenURL(perform: openLink)
    }

    private var showOnboarding: Binding<Bool> {
        Binding(
            get: { !settings.settings.hasOnboarded },
            set: { presented in
                if !presented { settings.settings.hasOnboarded = true }
            }
        )
    }

    private var showApp: Binding<Bool> {
        Binding(
            get: { pool.current != nil },
            set: { presented in
                if !presented { pool.close() }
            }
        )
    }

    /// `socblock://open/instagram` opens Instagram. Shortcuts can put such a
    /// link on the Home Screen, so each app gets its own icon.
    private func openLink(_ url: URL) {
        guard url.scheme?.lowercased() == "socblock", url.host?.lowercased() == "open" else { return }
        let id = url.pathComponents.filter { $0 != "/" }.first ?? ""
        guard !id.isEmpty else { return }
        pool.open(serviceID: id)
    }
}
