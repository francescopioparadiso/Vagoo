import SwiftUI

extension ContentView {
    func consumePendingDeepLink() {
        guard let url = deepLinks.pending else { return }
        deepLinks.pending = nil
        handleOpenURL(url)
    }

    func handleOpenURL(_ url: URL) {
        if url.scheme == "railapp" && url.host == "view-pass" {
            openPrincipalPassQR = true
            addPassSheet = true
            return
        }

        guard url.scheme == "railapp", ["view-ticket", "view-train"].contains(url.host),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let trainID = value("trainID").flatMap(UUID.init(uuidString:)) else { return }

        // A link can arrive over anything that happens to be open — a board sheet,
        // an import sheet — so clear the way to the journey it names.
        closeEverything(over: .today)

        // Then push, and only then. Asking for the journey in the same turn races
        // the sheet on its way out and arrives at an empty details screen.
        pendingRouteTask?.cancel()
        pendingRouteTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            ticketSeatID = value("seatID").flatMap(UUID.init(uuidString:))
            showTicketView = url.host == "view-ticket"
            scrollToNextStation = value("source") == TrainActivityLinks.liveActivitySource
            ticketTrainID = trainID
        }
    }
}
