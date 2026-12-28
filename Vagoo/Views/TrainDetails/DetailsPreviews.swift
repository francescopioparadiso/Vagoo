import SwiftUI
import CoreData

/// A stop `minutes` from now, arriving and leaving late by the delays given.
private func mockStop(
    _ name: String, _ platform: String, _ minutes: Double, isSelected: Bool = true, status: Int = 0,
    isCompleted: Bool = false, isInStation: Bool = false, arrivalDelay: Int = 0, departureDelay: Int = 0
) -> Stop {
    let time = Date().addingTimeInterval(minutes * 60)
    return Stop(
        id: UUID(), name: name, platform: platform, weather: "", is_selected: isSelected, status: status,
        is_completed: isCompleted, is_in_station: isInStation, dep_delay: departureDelay, arr_delay: arrivalDelay,
        dep_time_id: time, arr_time_id: time,
        dep_time_eff: time.addingTimeInterval(Double(departureDelay) * 60),
        arr_time_eff: time.addingTimeInterval(Double(arrivalDelay) * 60), ref_time: time
    )
}

private func detailsPreview(delay: Int = 0, issue: String = "", stops: [Stop], hasSeat: Bool = false) -> some View {
    let container = AppStore.makeInMemoryContainer()
    let context = container.viewContext
    let train = Train(
        id: UUID(), logo: "FR", number: "9612", identifier: "TS/9612/123456", provider: "trenitalia",
        last_update_time: Date(), delay: delay, direction: "Salerno", issue: issue
    )
    context.insert(train)
    for stop in stops {
        stop.id = train.id
        context.insert(stop)
    }
    if hasSeat { context.insert(Seat(id: UUID(), trainID: train.id, name: "Marco", carriage: "5", number: "12A")) }
    try? context.save()

    return NavigationStack {
        DetailsView(train: train, showTicketInitially: .constant(false), ticketSeatID: .constant(nil))
            .environment(\.managedObjectContext, context)
    }
}

private func shortRoute() -> [Stop] {
    [
        mockStop("Torino Porta Nuova", "3", 0),
        mockStop("Milano Centrale", "14", 60),
        mockStop("Bologna Centrale", "17", 140),
        mockStop("Roma Termini", "1", 300)
    ]
}

#Preview {
    detailsPreview(delay: 50, stops: [
        mockStop("Torino Porta Nuova", "3", 0, isCompleted: true),
        mockStop("Torino Porta Susa", "1", 10, isCompleted: true, arrivalDelay: 1, departureDelay: 2),
        mockStop("Vercelli", "2", 30, isSelected: false, isCompleted: true),
        mockStop("Novara", "3", 40, isSelected: false, isCompleted: true),
        mockStop("Milano Centrale", "14", 60, isInStation: true, arrivalDelay: 4, departureDelay: 5),
        mockStop("Milano Rogoredo", "6", 75),
        mockStop("Reggio Emilia AV", "1", 110, isSelected: false, status: 3),
        mockStop("Bologna Centrale", "17", 140),
        mockStop("Firenze S.M.N.", "9", 200, status: 2, arrivalDelay: 8, departureDelay: 10),
        mockStop("Roma Tiburtina", "13", 290, isSelected: false),
        mockStop("Roma Termini", "1", 300),
        mockStop("Napoli Centrale", "20", 360)
    ], hasSeat: true)
}

#Preview("Issue") {
    detailsPreview(issue: Train.cancelledIssue, stops: shortRoute())
}

#Preview("Generic Issue") {
    detailsPreview(issue: "Circolazione rallentata per guasto tecnico", stops: shortRoute())
}
