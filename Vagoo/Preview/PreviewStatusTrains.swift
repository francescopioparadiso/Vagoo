import Foundation
import CoreData
import UIKit

extension PreviewMockData {
    /// Searches made before.
    static var recentSearches: [RecentSearch] {
        let torino = StationSuggestion(name: "Torino Porta Nuova", code: "830000219")
        let milano = StationSuggestion(name: "Milano Centrale", code: "830001700")
        let firenze = StationSuggestion(name: "Firenze S. M. Novella", code: "830006421")
        let roma = StationSuggestion(name: "Roma Termini", code: "830008409")
        return [
            RecentSearch(departure: torino, arrival: roma),
            RecentSearch(departure: milano, arrival: roma),
            RecentSearch(departure: torino, arrival: firenze)
        ]
    }

    /// One train per situation, to try the details view by hand: under way, arrived, not
    /// departed yet and cancelled. Timed from the launch, so each is what it says at any hour.
    @MainActor
    static func makeStatusContainer() -> NSPersistentContainer {
        let container = AppStore.makeInMemoryContainer()
        let context = container.viewContext

        context.insert(UserProfile(name: "Francesco", photo: profilePhoto(), emails: [appleAccount(), googleAccount()]))

        // arrived, 5 minutes late
        insertStatusTrain(into: context, "FR", "9531", provider: "trenitalia", delay: 5, calls: [
            ("Torino Porta Nuova", -300, "12"), ("Torino Porta Susa", -290, "3"), ("Milano Centrale", -235, "9"),
            ("Reggio Emilia AV", -185, "1"), ("Bologna Centrale", -160, "17"), ("Firenze S.M.N.", -118, "8"),
            ("Roma Termini", -25, "4")
        ])
        // under way, 3 minutes late
        insertStatusTrain(into: context, "REG", "3224", id: detailsTrainID, provider: "trenitalia", delay: 3, calls: [
            ("Cuneo", -40, "3"), ("Centallo", -30, "1"), ("Fossano", -21, "4"), ("Savigliano", -13, "2"),
            ("Cavallermaggiore", -6, "1"), ("Carmagnola", 8, "3"), ("Torino Lingotto", 26, "2"),
            ("Torino Porta Nuova", 33, "14")
        ])
        // cancelled
        insertStatusTrain(into: context, "IC", "659", provider: "trenitalia", isCancelled: true, calls: [
            ("Genova Piazza Principe", 50, "11"), ("Sestri Levante", 95, "3"), ("La Spezia Centrale", 130, "4"),
            ("Pisa Centrale", 180, "3"), ("Livorno Centrale", 198, "2")
        ])
        // not departed yet, with no ticket yet either, unless the mailboxes are bringing it
        insertStatusTrain(into: context, "ITALO", "9923", id: bookedTrainID, provider: "italo", hasSeats: ScreenshotMode.isReadingMailboxes, calls: [
            ("Milano Centrale", 120, "7"), ("Milano Rogoredo", 130, "4"), ("Bologna Centrale", 185, "18"),
            ("Firenze S.M.N.", 225, "10"), ("Roma Termini", 320, "2"), ("Napoli Centrale", 395, "16")
        ])
        return container
    }

    /// Each call: the station, its departure in minutes from now, and the platform
    @MainActor
    private static func insertStatusTrain(
        into context: NSManagedObjectContext, _ logo: String, _ number: String, id: UUID = UUID(), provider: String, delay: Int = 0, isCancelled: Bool = false, hasSeats: Bool = true,
        calls: [(name: String, minutes: Int, platform: String)]
    ) {
        let now = Date()
        let train = Train(
            id: id, logo: logo, number: number, identifier: "\(logo)\(number)", provider: provider,
            last_update_time: now, delay: delay, direction: calls.last?.name ?? "",
            issue: isCancelled ? Train.cancelledIssue : ""
        )
        context.insert(train)

        for (i, call) in calls.enumerated() {
            let isFirst = i == 0, isLast = i == calls.count - 1
            let departure = now.addingTimeInterval(TimeInterval(call.minutes * 60))
            // a minute at the platform
            let arrival = isLast ? departure : departure.addingTimeInterval(-60)
            let late = TimeInterval(delay * 60)
            context.insert(Stop(
                id: train.id, name: call.name, platform: isCancelled ? "--" : call.platform, weather: "🌤️ 11°C",
                is_selected: true, status: isCancelled ? 3 : 0,
                is_completed: !isCancelled && (isFirst ? departure : arrival).addingTimeInterval(late) <= now,
                is_in_station: false,
                dep_delay: isLast ? 0 : delay, arr_delay: isFirst ? 0 : delay,
                dep_time_id: isLast ? .distantPast : departure,
                arr_time_id: isFirst ? .distantPast : arrival,
                dep_time_eff: isLast ? .distantPast : departure.addingTimeInterval(late),
                arr_time_eff: isFirst ? .distantPast : arrival.addingTimeInterval(late),
                ref_time: isFirst ? departure : arrival
            ))
        }

        guard hasSeats else { return }
        let ticket = UIImage(named: "sample_code")?.pngData()
        context.insert(Seat(id: UUID(), trainID: train.id, name: "Francesco", carriage: "4", number: "10C", image: ticket))
        context.insert(Seat(id: UUID(), trainID: train.id, name: "Andrea", carriage: "4", number: "10D", image: ticket))
    }

    /// Stands in for reading the mailboxes: after a moment a train turns up, the first time
    /// only, as an email already read brings nothing new.
    @MainActor
    static func findTrain(in context: NSManagedObjectContext) async {
        try? await Task.sleep(for: .seconds(3))
        guard !hasFoundTrain else { return }
        hasFoundTrain = true
        insertStatusTrain(into: context, "FR", "9658", provider: "trenitalia", calls: [
            ("Roma Termini", 420, "1"), ("Firenze S.M.N.", 512, "9"), ("Milano Centrale", 630, "14")
        ])
        try? context.save()
    }

    /// The same for the passes.
    @MainActor
    static func findPass(in context: NSManagedObjectContext) async {
        try? await Task.sleep(for: .seconds(3))
        guard !hasFoundPass, let pass = applePasses().first else { return }
        hasFoundPass = true
        EmailPassSyncService.savePass(
            pass, viewContext: context, existingPasses: (try? context.all(Pass.self)) ?? []
        )
    }

    @MainActor private static var hasFoundTrain = false
    @MainActor private static var hasFoundPass = false
}
