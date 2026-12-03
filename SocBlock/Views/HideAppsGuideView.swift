import SwiftUI

/// Explains how to put the original apps out of reach so SocBlock becomes the way in.
struct HideAppsGuideView: View {
    struct Step: Identifiable {
        let id: Int
        let symbol: String
        let title: String
        let detail: String
        let tag: String?
    }

    static let steps: [Step] = [
        Step(
            id: 1,
            symbol: "faceid",
            title: "Hide and lock the app",
            detail: "Touch and hold the app icon, tap Require Face ID, then Hide and Require Face ID. The app moves to the Hidden folder at the bottom of the App Library, and its notifications stop.",
            tag: "iOS 18 or later · Best"
        ),
        Step(
            id: 2,
            symbol: "rectangle.stack.badge.minus",
            title: "Or remove it from the Home Screen",
            detail: "Touch and hold the app icon, tap Remove App, then Remove from Home Screen. The app stays in the App Library with your data.",
            tag: nil
        ),
        Step(
            id: 3,
            symbol: "trash",
            title: "Or delete it",
            detail: "Touch and hold the app icon, tap Remove App, then Delete App. Your account isn't affected. Sign in inside SocBlock instead.",
            tag: nil
        ),
        Step(
            id: 4,
            symbol: "hourglass",
            title: "Add a Screen Time limit",
            detail: "In Settings, go to Screen Time, then App Limits, and add a 1-minute limit for the original apps. Ask someone you trust to set the Screen Time passcode.",
            tag: "Optional"
        ),
        Step(
            id: 5,
            symbol: "square.grid.3x3.topleft.filled",
            title: "Put SocBlock where the old app was",
            detail: "Drag SocBlock to the spot on your Home Screen or Dock that the old app used, so habit leads here.",
            tag: nil
        )
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("SocBlock can only guard what you open inside it. Put the original apps out of reach so SocBlock becomes the way in. Messages, calls and SMS keep working through SocBlock.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 12) {
                    ForEach(Self.steps) { step in
                        StepCard(step: step)
                    }
                }
            }
            .padding(Theme.pagePadding)
        }
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle("Hide the original apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct StepCard: View {
    let step: HideAppsGuideView.Step

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 14) {
                ServiceIcon(symbol: step.symbol, size: 40)
                VStack(alignment: .leading, spacing: 6) {
                    if let tag = step.tag {
                        Text(tag)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(step.title)
                        .font(.headline)
                    Text(step.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
