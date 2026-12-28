import SwiftUI

/// What Today and Past show with no trains in them, or with none left by a search.
struct EmptyTrains: View {
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    /// What was searched, when that is why nothing shows.
    let search: String?

    var body: some View {
        ContentUnavailableView {
            if search == nil {
                Label(title, systemImage: "exclamationmark.magnifyingglass")
            } else {
                Label("No results", systemImage: "magnifyingglass")
            }
        } description: {
            if let search {
                Text("No trains match \"\(search)\".")
            } else {
                Text(description)
            }
        }
        .padding()
        .foregroundStyle(Color.secondary)
        .fontDesign(appFontDesign)
    }
}
