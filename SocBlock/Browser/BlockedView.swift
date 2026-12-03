import SwiftUI

/// The screen shown when someone tries to enter a restricted zone.
/// There is no way through: the only action is to go back.
struct BlockedView: View {
    let zoneName: String
    let serviceName: String
    let message: String
    let attemptsToday: Int
    let onBack: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                Image(systemName: "hand.raised")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
                    .accessibilityHidden(true)

                Text("\(zoneName) is off-limits")
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.1)
                    .foregroundStyle(.secondary)
                    .padding(.top, 28)

                Text(message)
                    .font(.system(size: 28, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                Text(attemptLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .padding(.top, 18)

                Spacer(minLength: 24)

                Button(action: onBack) {
                    Text("Go back")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Capsule().fill(Color.primary))
                        .foregroundStyle(Color(.systemBackground))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Closes this message. The restricted page stays closed.")
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var attemptLine: String {
        let times = attemptsToday == 1 ? "1 attempt" : "\(attemptsToday) attempts"
        return "\(serviceName) · \(times) today"
    }
}

#if DEBUG
struct BlockedView_Previews: PreviewProvider {
    static var previews: some View {
        BlockedView(
            zoneName: "Reels",
            serviceName: "Instagram",
            message: "Reels are switched off. Send a friend a message instead.",
            attemptsToday: 3,
            onBack: {}
        )
    }
}
#endif
