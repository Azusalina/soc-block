import SwiftUI

@main
struct SocBlockApp: App {
    @StateObject private var settings = SettingsStore()
    @StateObject private var stats = StatsStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(stats)
        }
        .onChange(of: scenePhase) { phase in
            stats.setAppActive(phase == .active)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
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

    private var showOnboarding: Binding<Bool> {
        Binding(
            get: { !settings.settings.hasOnboarded },
            set: { presented in
                if !presented { settings.settings.hasOnboarded = true }
            }
        )
    }
}
