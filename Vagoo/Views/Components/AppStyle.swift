import SwiftUI

/// Behind every screen: what a list has behind its rows, so a screen looks the same
/// with its list, without it, and while one replaces the other.
let appBackgroundColor = Color(.systemGroupedBackground)
/// The cards of a list. Set by hand, or in the left column of a wide window they turn gray.
let appCardColor = Color(.secondarySystemGroupedBackground)

extension View {
    /// Applies a modifier only when a condition holds.
    ///
    /// Branching like this re-identifies the view when the condition flips, so use
    /// it only for a condition fixed for the life of the view — a `let` passed in
    /// at construction, not a piece of state.
    @ViewBuilder
    func applyingIf<Modified: View>(_ condition: Bool, _ transform: (Self) -> Modified) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}
