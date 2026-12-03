import SwiftUI
import UIKit

/// Design tokens. SocBlock uses system typography and materials, a calm
/// monochrome interface, and color only where it carries meaning (charts).
enum Theme {
    static let cardRadius: CGFloat = 22
    static let pagePadding: CGFloat = 20

    static let page = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
    static let iconFill = Color(.tertiarySystemFill)

    /// Categorical chart colors, assigned to services by their position in the
    /// app list so a service keeps its color whatever the filter. The order is
    /// the validated colorblind-safe order; light and dark are separate steps.
    static let series: [Color] = [
        dynamic(light: 0x257DE0, dark: 0x338CED), // blue
        dynamic(light: 0xF47230, dark: 0xE76624), // orange
        dynamic(light: 0x00B894, dark: 0x00A888), // aqua
        dynamic(light: 0xF2A600, dark: 0xD28E05), // yellow
        dynamic(light: 0xEE7FAC, dark: 0xE24D8B), // magenta
        dynamic(light: 0x008A17, dark: 0x0AAC23), // green
        dynamic(light: 0x6A4CE2, dark: 0x9887EF), // violet
        dynamic(light: 0xEC4647, dark: 0xEB6263)  // red
    ]

    /// Services past the eighth fold into "Other".
    static let otherSeries = dynamic(light: 0x8E8E93, dark: 0x8E8E93)

    /// Single-series marks (blocked attempts) stay neutral.
    static let neutralMark = dynamic(light: 0x5C5C60, dark: 0xA1A1A6)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum Format {
    /// `1h 12m`, `42m`, `<1m` or `0m`.
    static func duration(_ seconds: Double) -> String {
        guard seconds >= 1 else { return "0m" }
        let minutes = Int(seconds / 60)
        if minutes == 0 { return "<1m" }
        let hours = minutes / 60
        let rest = minutes % 60
        return hours > 0 ? "\(hours)h \(rest)m" : "\(rest)m"
    }

    static func count(_ value: Int, _ singular: String, _ plural: String) -> String {
        "\(value) \(value == 1 ? singular : plural)"
    }
}

/// A service's symbol in a soft rounded square.
struct ServiceIcon: View {
    let symbol: String
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(Theme.iconFill)
            )
            .accessibilityHidden(true)
    }
}

/// A grouped-background card.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.card)
            )
    }
}

/// Small uppercase heading above a group of content.
struct SectionHeading: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.6)
            .padding(.horizontal, 4)
    }
}

/// Subtle press feedback for cards and tiles.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
