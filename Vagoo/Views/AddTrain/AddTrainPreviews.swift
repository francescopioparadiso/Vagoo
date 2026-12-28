import SwiftUI
import CoreData

#Preview("Add Train View") {
    let container = AppStore.makeInMemoryContainer()

    return Color(uiColor: .systemBackground)
        .sheet(isPresented: .constant(true)) {
            AddTrainView(previewView: .addTrain)
                .environment(\.managedObjectContext, container.viewContext)
        }
}

#Preview("Choose Stops View") {

    let start = Date()
    let mockStops: [[String: Any]] = [
        ["name": "Torino Porta Nuova", "ref_time": start],
        ["name": "Torino Porta Susa", "ref_time": start.addingTimeInterval(600)],      // +10 min
        ["name": "Milano Centrale", "ref_time": start.addingTimeInterval(3600)],        // +1 hour
        ["name": "Reggio Emilia AV", "ref_time": start.addingTimeInterval(5400)],       // +1.5 hours
        ["name": "Bologna Centrale", "ref_time": start.addingTimeInterval(7200)],       // +2 hours
        ["name": "Firenze S.M.N.", "ref_time": start.addingTimeInterval(10800)],       // +3 hours
        ["name": "Roma Tiburtina", "ref_time": start.addingTimeInterval(16200)],        // +4.5 hours
        ["name": "Roma Termini", "ref_time": start.addingTimeInterval(17100)],          // +4h 45m
        ["name": "Napoli Afragola", "ref_time": start.addingTimeInterval(20700)],       // +5h 45m
        ["name": "Napoli Centrale", "ref_time": start.addingTimeInterval(21600)],       // +6 hours
        ["name": "Salerno", "ref_time": start.addingTimeInterval(23400)]                // +6.5 hours
    ]

    let container = AppStore.makeInMemoryContainer()

    return Color(uiColor: .systemBackground)
        .sheet(isPresented: .constant(true)) {
            AddTrainView(
                previewView: .chooseStops,
                stopsFetched: mockStops,
                stopsSelected: [mockStops[0], mockStops[1]]
            )
            .environment(\.managedObjectContext, container.viewContext)
        }
}

#Preview("Choose Train - number search") {
    let container = AppStore.makeInMemoryContainer()

    let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!

    // mock trains for number "757"
    let trainsFetched: [UUID: [String: Any]] = [
        UUID(): [
            "number": "757",
            "logo": "FR",
            "stops": [
                ["name": "Milano Centrale", "ref_time": start],
                ["name": "Roma Termini", "ref_time": start.addingTimeInterval(3 * 3600)]
            ]
        ],
        UUID(): [
            "number": "757",
            "logo": "IC",
            "stops": [
                ["name": "Torino Porta Nuova", "ref_time": start.addingTimeInterval(1800)],
                ["name": "Napoli Centrale", "ref_time": start.addingTimeInterval(6 * 3600)]
            ]
        ]
    ]

    return Color(uiColor: .systemBackground)
        .sheet(isPresented: .constant(true)) {
            AddTrainView(
                previewView: .chooseTrain,
                searchType: .number,
                fetching: .success,
                trainsFetched: trainsFetched
            )
            .environment(\.managedObjectContext, container.viewContext)
        }
}

#Preview("Choose Train - stations search") {
    let container = AppStore.makeInMemoryContainer()

    let solutionsFetched = PreviewMockData.chooseTrainSolutions()

    return Color(uiColor: .systemBackground)
        .sheet(isPresented: .constant(true)) {
            AddTrainView(
                previewView: .chooseTrain,
                searchType: .stations,
                fetching: .success,
                solutionsFetched: solutionsFetched
            )
            .environment(\.managedObjectContext, container.viewContext)
        }
        .environment(\.locale, Locale(identifier: "it"))
}
