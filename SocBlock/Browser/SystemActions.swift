import MessageUI
import UIKit

/// Hands phone, SMS, FaceTime and mail to iOS, and composes SMS / iMessage
/// inside SocBlock when the device can send messages.
@MainActor
enum SystemActions {
    private static let composeDelegate = MessageComposeDelegate()

    static var canComposeMessages: Bool {
        MFMessageComposeViewController.canSendText()
    }

    static func open(_ url: URL) {
        if url.scheme?.lowercased() == "sms" {
            let draft = SMSDraft(url: url)
            composeMessage(recipients: draft.recipients, body: draft.body)
            return
        }
        UIApplication.shared.open(url)
    }

    /// Opens the in-app message composer, or the Messages app if composing
    /// isn't available on this device.
    static func composeMessage(recipients: [String] = [], body: String? = nil) {
        guard canComposeMessages else {
            let target = recipients.isEmpty ? "sms:" : "sms:" + recipients.joined(separator: ",")
            if let url = URL(string: target) {
                UIApplication.shared.open(url)
            }
            return
        }
        let controller = MFMessageComposeViewController()
        controller.recipients = recipients
        controller.body = body
        controller.messageComposeDelegate = composeDelegate
        present(controller)
    }

    /// Presents a UIKit controller over whatever SocBlock is showing.
    @discardableResult
    static func present(_ controller: UIViewController) -> Bool {
        guard let top = topViewController() else { return false }
        top.present(controller, animated: true)
        return true
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

/// Recipients and body parsed from an `sms:` link, such as
/// `sms:+15550100&body=Hi` or `sms:+15550100,+15550101?body=Hi`.
struct SMSDraft: Equatable {
    var recipients: [String]
    var body: String?

    init(url: URL) {
        var text = url.absoluteString
        if let colon = text.firstIndex(of: ":") {
            text = String(text[text.index(after: colon)...])
        }
        while text.hasPrefix("/") {
            text.removeFirst()
        }

        let split = text.firstIndex { $0 == "?" || $0 == "&" }
        let recipientPart = split.map { String(text[..<$0]) } ?? text
        let queryPart = split.map { String(text[text.index(after: $0)...]) } ?? ""

        recipients = recipientPart
            .split(separator: ",")
            .map { String($0).removingPercentEncoding ?? String($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        body = nil
        for pair in queryPart.split(separator: "&") {
            let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces.count == 2, pieces[0].lowercased() == "body" else { continue }
            let raw = String(pieces[1]).replacingOccurrences(of: "+", with: " ")
            body = raw.removingPercentEncoding ?? raw
        }
    }
}

private final class MessageComposeDelegate: NSObject, MFMessageComposeViewControllerDelegate {
    func messageComposeViewController(
        _ controller: MFMessageComposeViewController,
        didFinishWith result: MessageComposeResult
    ) {
        controller.dismiss(animated: true)
    }
}
