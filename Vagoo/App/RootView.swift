import SwiftUI

/// The app, under the onboarding the first time. The app is there from the start, so a
/// train shared with someone who has just installed Vagoo is still taken in.
struct RootView: View {
    @AppStorage(Onboarding.doneKey) private var isOnboarded = false

    var body: some View {
        ZStack {
            ContentView()
                .accessibilityHidden(!isOnboarded)

            if !isOnboarded {
                Onboarding { isOnboarded = true }
                    .transition(.opacity)
            }
        }
        .animation(.smooth, value: isOnboarded)
    }
}
