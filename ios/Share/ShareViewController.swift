import SwiftUI
import UIKit

/// The share extension's entry. It stays clear over the other app and puts tur's sheet at the bottom, as the system's
/// own sheet: its grabber, its corners, and a swipe down to close.
final class ShareViewController: UIViewController, UIAdaptivePresentationControllerDelegate {
    private var ticket: ShareTicket?
    private var started = false
    private var closed = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        // A call, a locked screen, another app: the sheet may never be closed by hand. What was typed is kept now.
        for name in [Notification.Name.NSExtensionHostWillResignActive, .NSExtensionHostDidEnterBackground] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.ticket?.keep() }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task {
            let input = await ShareInput.read(extensionContext)
            guard input.text != nil || input.link != nil else { return close() }
            // The ticket is dropped on the phone, with its number, before anything is shown.
            let ticket = ShareTicket(text: input.text, link: input.link)
            self.ticket = ticket
            let sheet = UIHostingController(rootView: ShareSheet(ticket: ticket, grow: { [weak self] in self?.grow() },
                                                                 close: { [weak self] in self?.close() }))
            sheet.view.backgroundColor = UIColor(Theme.paper)
            if let look = sheet.sheetPresentationController {
                look.detents = [.medium(), .large()]
                look.prefersGrabberVisible = true
                look.preferredCornerRadius = 16
            }
            sheet.presentationController?.delegate = self
            present(sheet, animated: true)
        }
    }

    /// The keyboard would cover a half-height sheet's field.
    private func grow() {
        guard let look = presentedViewController?.sheetPresentationController else { return }
        look.animateChanges { look.selectedDetentIdentifier = .large }
    }

    /// Swiped down: the same as "סיום".
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        close()
    }

    private func close() {
        guard !closed else { return }
        closed = true
        ticket?.finish()
        extensionContext?.completeRequest(returningItems: nil)
    }
}
