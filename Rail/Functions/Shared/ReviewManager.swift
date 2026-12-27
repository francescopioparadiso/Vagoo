import StoreKit
import SwiftUI

@MainActor
class ReviewManager {
    static let shared = ReviewManager()

    private init() {}

    /// False on the very first launch, before the main screen has shown.
    static var hasLaunchedBefore: Bool { UserDefaults.standard.integer(forKey: "appLaunchCount") > 0 }

    func requestReviewIfAppropriate(action: RequestReviewAction) {
        guard !ScreenshotMode.isActive else { return }
        let currentCount = UserDefaults.standard.integer(forKey: "appLaunchCount")
        let newCount = currentCount + 1
        UserDefaults.standard.set(newCount, forKey: "appLaunchCount")

        let significantInteractions = [5, 10, 20, 30, 50, 75, 100, 200, 300, 500, 1000]

        if significantInteractions.contains(newCount) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                action()
            }
        }
    }
}
