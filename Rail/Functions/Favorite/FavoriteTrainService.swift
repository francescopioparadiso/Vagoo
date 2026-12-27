import Foundation
import CoreData
import WidgetKit

struct PreparedFavoriteTrain {
    let info: [String: Any]
    let fromStation: String
    let toStation: String
}

struct PreparedSolutionSegment {
    let info: [String: Any]
    let fromStation: String
    let toStation: String
    /// When the journey search has the train leaving `fromStation` and reaching
    /// `toStation`, which finds those stops when the two sources name them apart.
    let departureTime: Date
    let arrivalTime: Date
    let dayOffset: Int
}

enum SolutionSegmentResolver {
    static func resolve(_ segment: SolutionSegment) async -> PreparedSolutionSegment? {
        if segment.isItalo {
            // the live feed knows today's run once it is close; any other day, or
            // a train not yet in the feed, comes from the booking timetable
            var info: [String: Any]?
            if Calendar.current.isDateInToday(segment.departureTime) {
                info = await ItaloAPI().info(identifier: segment.number)
            }
            if info == nil,
               let from = ItaloAPI.station(code: segment.stationCode),
               let to = ItaloAPI.station(named: segment.destination) {
                info = await ItaloAPI.scheduledInfo(number: segment.number, from: from, to: to, on: segment.departureTime)
            }
            guard let info else { return fromSolution(segment) }
            return PreparedSolutionSegment(
                info: info,
                fromStation: segment.origin,
                toStation: segment.destination,
                departureTime: segment.departureTime,
                arrivalTime: segment.arrivalTime,
                dayOffset: 0
            )
        }

        let identifiers = await TrenitaliaAPI().trainList(number: segment.number, code: segment.stationCode)

        let segmentDay = Calendar.current.startOfDay(for: segment.departureTime)
        var targetIdentifier = identifiers.first
        var dayOffset = 0

        if let exactId = identifiers.first(where: { id in
            guard let tsString = id.split(separator: "/").last, let ms = Double(tsString) else { return false }
            return Calendar.current.isDate(Date(timeIntervalSince1970: ms / 1000), inSameDayAs: segmentDay)
        }) {
            targetIdentifier = exactId
        } else if let firstId = identifiers.first {
            if let tsString = firstId.split(separator: "/").last, let ms = Double(tsString) {
                let firstIdDay = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: ms / 1000))
                dayOffset = Calendar.current.dateComponents([.day], from: firstIdDay, to: segmentDay).day ?? 0
            }
        }

        // viaggiatreno only knows the runs around today, so a train that isn't
        // one of them (a December train that doesn't run today) came back with
        // nothing and was dropped without a word
        guard let identifier = targetIdentifier,
              var info = await TrenitaliaAPI().info(identifier: identifier) else {
            return segment.isBus ? nil : fromSolution(segment)
        }

        // today's run stands in for the day's timetable; the identifier points
        // at the day itself, so updates on the day follow the right run
        if dayOffset != 0 {
            info["identifier"] = viaggiatrenoIdentifier(identifier, on: segmentDay)
        }

        return PreparedSolutionSegment(
            info: info,
            fromStation: segment.origin,
            toStation: segment.destination,
            departureTime: segment.departureTime,
            arrivalTime: segment.arrivalTime,
            dayOffset: dayOffset
        )
    }

    /// The train as the journey search described it: just where it's boarded
    /// and left, filled in with the rest once it's running and can be updated.
    private static func fromSolution(_ segment: SolutionSegment) -> PreparedSolutionSegment {
        func stop(_ name: String, at time: Date) -> [String: Any] {
            [
                "name": name,
                "platform": "-",
                "status": 0,
                "is_completed": false,
                "is_in_station": false,
                "dep_delay": 0,
                "arr_delay": 0,
                "dep_time_id": time,
                "arr_time_id": time,
                "dep_time_eff": time,
                "arr_time_eff": time,
                "ref_time": time
            ]
        }

        let day = Calendar.current.startOfDay(for: segment.departureTime)
        let info: [String: Any] = [
            "logo": segment.logo,
            "number": segment.number,
            "identifier": segment.isItalo
                ? segment.number
                : viaggiatrenoIdentifier("\(segment.stationCode)/\(segment.number)/0", on: day),
            "provider": segment.isItalo ? "italo" : "trenitalia",
            // never updated, so the first refresh on the day goes ahead
            "last_update_time": Date.distantPast,
            "delay": 0,
            "direction": "",
            "issue": "",
            "stops": [
                stop(segment.origin, at: segment.departureTime),
                stop(segment.destination, at: segment.arrivalTime)
            ]
        ]

        return PreparedSolutionSegment(
            info: info,
            fromStation: segment.origin,
            toStation: segment.destination,
            departureTime: segment.departureTime,
            arrivalTime: segment.arrivalTime,
            dayOffset: 0
        )
    }

    /// "S08409/9512/<day in ms>": the run of that train on `day`.
    private static func viaggiatrenoIdentifier(_ identifier: String, on day: Date) -> String {
        let milliseconds = Int(day.timeIntervalSince1970 * 1000)
        return (identifier.split(separator: "/").dropLast().map(String.init) + [String(milliseconds)])
            .joined(separator: "/")
    }

    static func resolveAll(_ segments: [SolutionSegment]) async -> [PreparedSolutionSegment] {
        await withTaskGroup(of: (Int, PreparedSolutionSegment?).self) { group in
            for (index, segment) in segments.enumerated() {
                group.addTask {
                    let prepared = await resolve(segment)
                    return (index, prepared)
                }
            }

            var results: [(Int, PreparedSolutionSegment)] = []
            for await (index, prepared) in group {
                if let prepared {
                    results.append((index, prepared))
                }
            }
            return results.sorted(by: { $0.0 < $1.0 }).map(\.1)
        }
    }
}

enum FavoriteTrainService {
    @MainActor
    @discardableResult
    static func savePreparedTrain(
        _ prepared: PreparedFavoriteTrain,
        viewContext: NSManagedObjectContext,
        profile: UserProfile?
    ) -> Train {
        let (train, addedStops) = insert(prepared, into: viewContext)
        try? viewContext.save()

        if let profile, profile.calendarSettings.autoSyncToCalendar {
            let settings = profile.calendarSettings
            Task {
                await CalendarManager.shared.syncTrainEvent(
                    train: train,
                    stops: addedStops,
                    seats: [],
                    titleFormat: settings.titleFormat,
                    calendarIdentifier: settings.calendarIdentifier,
                    travelTime: settings.travelTime
                )
            }
        }

        reloadWidgetTimelines()
        return train
    }

    /// Turns a resolved journey into a train and its stops inside `viewContext`,
    /// without committing, syncing a calendar or touching the widgets.
    ///
    /// Kept apart from saving so the same mapping can fill a throwaway store for a
    /// journey being looked at before it is added to the app at all.
    @MainActor
    @discardableResult
    static func insert(
        _ prepared: PreparedFavoriteTrain,
        into viewContext: NSManagedObjectContext
    ) -> (train: Train, stops: [Stop]) {
        let id = UUID()
        let info = prepared.info

        let train = Train(
            id: id,
            logo: info["logo"] as? String ?? "",
            number: info["number"] as? String ?? "",
            identifier: info["identifier"] as? String ?? "",
            provider: info["provider"] as? String ?? "",
            last_update_time: info["last_update_time"] as? Date ?? Date(),
            delay: info["delay"] as? Int ?? 0,
            direction: info["direction"] as? String ?? "",
            issue: info["issue"] as? String ?? ""
        )
        viewContext.insert(train)

        let stops = info["stops"] as? [[String: Any]] ?? []
        let names = stops.compactMap { $0["name"] as? String }
        let fromIdx = names.firstIndex(of: prepared.fromStation)
        let toIdx = names.firstIndex(of: prepared.toStation)

        var addedStops: [Stop] = []
        for (index, stop) in stops.enumerated() {
            let isSelected: Bool = {
                guard let fromIdx, let toIdx else { return false }
                return index >= fromIdx && index <= toIdx
            }()

            let stopToAdd = Stop(
                id: id,
                name: stop["name"] as? String ?? "",
                platform: stop["platform"] as? String ?? "",
                weather: "",
                is_selected: isSelected,
                status: stop["status"] as? Int ?? 0,
                is_completed: stop["is_completed"] as? Bool ?? false,
                is_in_station: stop["is_in_station"] as? Bool ?? false,
                dep_delay: stop["dep_delay"] as? Int ?? 0,
                arr_delay: stop["arr_delay"] as? Int ?? 0,
                dep_time_id: stop["dep_time_id"] as? Date ?? .distantPast,
                arr_time_id: stop["arr_time_id"] as? Date ?? .distantPast,
                dep_time_eff: stop["dep_time_eff"] as? Date ?? .distantPast,
                arr_time_eff: stop["arr_time_eff"] as? Date ?? .distantPast,
                ref_time: stop["ref_time"] as? Date ?? .distantPast
            )
            viewContext.insert(stopToAdd)
            addedStops.append(stopToAdd)
        }

        return (train, addedStops)
    }
}
