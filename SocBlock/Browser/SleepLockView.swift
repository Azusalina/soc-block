import SwiftUI

/// Shown when Sleep Mode keeps an app closed. Like the block screen, the only
/// way on is to leave.
struct SleepLockView: View {
    /// The app that was refused, or `nil` for all apps.
    let serviceName: String?
    /// When the app opens again.
    let reopensAt: Date?
    let buttonTitle: String
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                Image(systemName: "moon.zzz")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
                    .accessibilityHidden(true)

                Text(SleepSchedule.zoneName)
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.1)
                    .foregroundStyle(.secondary)
                    .padding(.top, 28)

                Text(headline)
                    .font(.system(size: 28, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                Text("Your apps are resting. You can too.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 18)

                Spacer(minLength: 24)

                Button(action: onClose) {
                    Text(buttonTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Capsule().fill(Color.primary))
                        .foregroundStyle(Color(.systemBackground))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var headline: String {
        guard let reopensAt else {
            return serviceName.map { "\($0) is closed for the night." } ?? "Your apps are closed for the night."
        }
        let time = reopensAt.formatted(date: .omitted, time: .shortened)
        return serviceName.map { "\($0) opens again at \(time)." } ?? "Apps open again at \(time)."
    }
}

#if DEBUG
struct SleepLockView_Previews: PreviewProvider {
    static var previews: some View {
        SleepLockView(
            serviceName: "Instagram",
            reopensAt: Date().addingTimeInterval(6 * 3600),
            buttonTitle: "OK",
            onClose: {}
        )
    }
}
#endif
