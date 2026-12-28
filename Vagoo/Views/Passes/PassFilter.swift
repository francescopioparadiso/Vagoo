import SwiftUI

enum PassFilter: CaseIterable {
    case all, active, expired

    var text: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .active: "Active"
        case .expired: "Expired"
        }
    }

    func matches(_ pass: Pass) -> Bool {
        self == .all || pass.isValid == (self == .active)
    }

    /// What the list says when nothing matches.
    var emptyState: (title: LocalizedStringKey, icon: String, description: LocalizedStringKey) {
        switch self {
        case .all:
            ("No passes", "ticket.fill", "Add a new pass using the button below.")
        case .active:
            ("No active passes", "checkmark.circle", "Change the filter to All or Expired to see other passes.")
        case .expired:
            ("No expired passes", "clock.badge.exclamationmark", "Change the filter to All or Active to see other passes.")
        }
    }
}

extension Pass {
    /// Still good today: its last day counts.
    var isValid: Bool { expiry_date >= Calendar.current.startOfDay(for: Date()) }
    var startYear: Int { Calendar.current.component(.year, from: start_date) }
}
