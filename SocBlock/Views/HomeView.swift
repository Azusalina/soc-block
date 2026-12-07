import Combine
import SwiftUI

/// The Apps tab: today's summary, Sleep Mode, the chosen apps, and a way to message people.
struct HomeView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @EnvironmentObject private var pool: BrowserPool
    @State private var now = Date()

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    todaySummary
                    sleepBanner
                    appsGrid
                    stayInTouch
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.page.ignoresSafeArea())
            .navigationTitle("SocBlock")
        }
        .onReceive(clock) { now = $0 }
    }

    // MARK: Sections

    @ViewBuilder
    private var sleepBanner: some View {
        let sleep = settings.settings.sleep
        if let window = sleep.activeWindow(at: now) {
            SleepBanner(
                title: "Sleep Mode is on",
                detail: "Apps open again at \(window.end.formatted(date: .omitted, time: .shortened)).",
                isActive: true
            )
        } else if let next = sleep.nextWindow(after: now), next.start.timeIntervalSince(now) < 3 * 3600 {
            SleepBanner(
                title: "Sleep Mode at \(next.start.formatted(date: .omitted, time: .shortened))",
                detail: "Apps lock then until \(next.end.formatted(date: .omitted, time: .shortened)).",
                isActive: false
            )
        }
    }

    private var todaySummary: some View {
        let today = stats.day(Date())
        return Card(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 28) {
                    SummaryFigure(value: Format.duration(today.totalSeconds), label: "in apps today")
                    SummaryFigure(value: "\(today.totalAttempts)", label: "blocked")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var appsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Your apps")
            if settings.visibleServices.isEmpty {
                Card(padding: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No apps yet")
                            .font(.headline)
                        Text("Turn apps on in Settings, or add any website.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(settings.visibleServices) { service in
                        Button {
                            pool.open(service)
                        } label: {
                            ServiceTile(
                                service: service,
                                seconds: stats.day(Date()).seconds[service.id] ?? 0,
                                isSleeping: settings.settings.sleep.isLocked(serviceID: service.id, at: now)
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            Button {
                                settings.setVisible(false, serviceID: service.id)
                            } label: {
                                Label("Hide from Apps tab", systemImage: "eye.slash")
                            }
                        }
                    }
                }
                Text("Touch and hold an app to hide it. Bring it back in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var stayInTouch: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Stay in touch")
            Button {
                SystemActions.composeMessage()
            } label: {
                Card {
                    HStack(spacing: 14) {
                        ServiceIcon(symbol: "message", size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("New message")
                                .font(.headline)
                            Text("Send an SMS or iMessage without leaving SocBlock.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(PressableStyle())
            .foregroundStyle(.primary)
        }
    }
}

private struct SummaryFigure: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 34, weight: .semibold))
                .contentTransition(.numericText())
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SleepBanner: View {
    let title: String
    let detail: String
    let isActive: Bool

    var body: some View {
        Card {
            HStack(spacing: 14) {
                ServiceIcon(symbol: isActive ? "moon.zzz.fill" : "moon", size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ServiceTile: View {
    let service: Service
    let seconds: Double
    var isSleeping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ServiceIcon(symbol: service.symbol, size: 40)
                Spacer(minLength: 0)
                if isSleeping {
                    Image(systemName: "moon.zzz.fill")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("Closed by Sleep Mode")
                } else if service.enabledZoneCount > 0 {
                    Image(systemName: "hand.raised.fill")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("Has blocked zones")
                }
            }
            Spacer(minLength: 18)
            Text(service.name)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(seconds > 0 ? "\(Format.duration(seconds)) today" : blockedSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(Theme.card)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(service.name) inside SocBlock")
    }

    private var blockedSummary: String {
        let names = service.zones.filter(\.isEnabled).map(\.name)
        return names.isEmpty ? service.displayHost : "No " + names.joined(separator: ", ")
    }
}
