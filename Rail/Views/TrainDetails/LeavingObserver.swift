import SwiftUI

/// Tells when its screen is done sliding in, when it starts to go away, and when it is back,
/// as after a swipe back that is let go halfway. SwiftUI's `onDisappear` comes only once the
/// other screen is there.
struct LeavingObserver: UIViewControllerRepresentable {
    let onShown: () -> Void
    let onChange: (Bool) -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onShown = onShown
        controller.onChange = onChange
    }

    final class Controller: UIViewController {
        var onShown: (() -> Void)?
        var onChange: ((Bool) -> Void)?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            onChange?(false)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onShown?()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            onChange?(true)
        }
    }
}
