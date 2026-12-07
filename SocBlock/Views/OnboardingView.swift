import SwiftUI

/// First launch: what SocBlock does, which apps to use, and hiding the originals.
struct OnboardingView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var step = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    switch step {
                    case 0: welcome
                    case 1: chooseApps
                    default: hideOriginals
                    }
                }
                .frame(maxWidth: 520, maxHeight: .infinity, alignment: .topLeading)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))

                primaryButton
                    .frame(maxWidth: 520)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background(Color(.systemBackground).ignoresSafeArea())
            .animation(.easeInOut(duration: 0.25), value: step)
        }
    }

    // MARK: Steps

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Use your apps.\nSkip the pull.")
                        .font(.system(size: 36, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("SocBlock runs the apps you choose inside itself, full screen like the real ones, and keeps the parts that pull you in, such as Reels and Shorts, closed.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: 22) {
                    Feature(symbol: "hand.raised", title: "Blocks what you choose", detail: "Pick the zones per app. Your own message appears when you try to enter one.")
                    Feature(symbol: "chart.bar", title: "Shows where time goes", detail: "Time, opens and blocked attempts per app, kept on this device.")
                    Feature(symbol: "message", title: "Keeps you in touch", detail: "Messages, calls and SMS keep working through SocBlock.")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var chooseApps: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Choose your apps")
                    .font(.system(size: 30, weight: .bold))
                Text("These appear on the Apps tab. You can change them and add any website later in Settings.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 48)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(settings.services.enumerated()), id: \.element.id) { index, service in
                        if index > 0 {
                            Divider().padding(.leading, 56)
                        }
                        Toggle(isOn: Binding(
                            get: { settings.service(id: service.id)?.isEnabled ?? false },
                            set: { settings.setVisible($0, serviceID: service.id) }
                        )) {
                            HStack(spacing: 14) {
                                ServiceIcon(symbol: service.symbol, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(service.name)
                                        .font(.body.weight(.medium))
                                    Text(zoneSummary(service))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 10)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var hideOriginals: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Hide the originals")
                        .font(.system(size: 30, weight: .bold))
                    Text("SocBlock only guards what you open inside it. If the original apps are still on your phone, put them out of reach so this becomes the way in. Already deleted them? You're set.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: 22) {
                    Feature(symbol: "faceid", title: "Hide and lock", detail: "Touch and hold the app icon, then Require Face ID › Hide and Require Face ID.")
                    Feature(symbol: "rectangle.stack.badge.minus", title: "Or remove from the Home Screen", detail: "Touch and hold, then Remove App › Remove from Home Screen.")
                    Feature(symbol: "square.grid.3x3.topleft.filled", title: "Put SocBlock in its place", detail: "Habit then leads here instead.")
                }

                NavigationLink {
                    HideAppsGuideView()
                } label: {
                    Text("All options")
                        .font(.body.weight(.medium))
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var primaryButton: some View {
        Button {
            if step < 2 {
                step += 1
            } else {
                settings.settings.hasOnboarded = true
            }
        } label: {
            Text(step < 2 ? "Continue" : "Start")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Capsule().fill(Color.primary))
                .foregroundStyle(Color(.systemBackground))
        }
        .buttonStyle(PressableStyle())
        .padding(.top, 12)
    }

    private func zoneSummary(_ service: Service) -> String {
        let names = service.zones.filter(\.isEnabled).map(\.name)
        return names.isEmpty ? service.displayHost : "Blocks " + names.joined(separator: ", ")
    }
}

private struct Feature: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .regular))
                .frame(width: 32)
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
