import CoreData

/// Finding a journey's trains and keeping them, for Add Train and for the assistant.
enum JourneyService {
    // MARK: - Search

    /// Trenitalia's journeys for one leg, with Italo's direct trains among them
    /// when Italo serves both ends.
    static func solutions(for leg: JourneyLeg, windowHours: Int = 3) async -> [Solution] {
        async let trenitalia = TrenitaliaAPI().trainSolutions(
            departureLocationId: leg.originCode,
            arrivalLocationId: leg.destinationCode,
            departureTime: leg.date,
            windowHours: windowHours
        )
        async let italo = ItaloAPI().trainSolutions(
            origin: leg.origin,
            departureLocationId: leg.originCode,
            destination: leg.destination,
            arrivalLocationId: leg.destinationCode,
            departureTime: leg.date
        )
        return (await trenitalia + italo).sorted { $0.departureTime < $1.departureTime }
    }

    // MARK: - Save

    /// Each train is saved on its own; the ones taken together share a journey.
    static func save(_ segments: [PreparedSolutionSegment], in context: NSManagedObjectContext) {
        let journeyID = segments.count > 1 ? UUID() : nil
        for segment in segments {
            save(segment, journeyID: journeyID, in: context)
        }
    }

    private static func save(_ prepared: PreparedSolutionSegment, journeyID: UUID?, in context: NSManagedObjectContext) {
        let id = UUID()
        let info = prepared.info
        // another day's run has the same timetable, but none of today's delays and progress
        let isOtherDay = prepared.dayOffset != 0

        func moved(_ date: Date) -> Date {
            isOtherDay ? Calendar.current.date(byAdding: .day, value: prepared.dayOffset, to: date) ?? date : date
        }

        context.insert(Train(
            id: id,
            logo: info["logo"] as? String ?? "",
            number: info["number"] as? String ?? "",
            identifier: info["identifier"] as? String ?? "",
            provider: info["provider"] as? String ?? "",
            last_update_time: moved(info["last_update_time"] as? Date ?? Date()),
            delay: isOtherDay ? 0 : info["delay"] as? Int ?? 0,
            direction: info["direction"] as? String ?? "",
            issue: info["issue"] as? String ?? "",
            journeyID: journeyID
        ))

        let stops = info["stops"] as? [[String: Any]] ?? []
        // lefrecce and viaggiatreno don't always name a station alike ("Firenze
        // S. M. Novella" against "Firenze Santa Maria Novella"), so a stop the name
        // can't find is the one the train leaves, or reaches, at the searched time
        func index(of name: String, or time: Date, _ key: String) -> Int? {
            stops.firstIndex { $0["name"] as? String == name } ?? stops.firstIndex {
                guard let scheduled = $0[key] as? Date else { return false }
                return abs(moved(scheduled).timeIntervalSince(time)) < 60
            }
        }
        let first = index(of: prepared.fromStation, or: prepared.departureTime, "dep_time_id")
        let last = index(of: prepared.toStation, or: prepared.arrivalTime, "arr_time_id")

        for (i, stop) in stops.enumerated() {
            func date(_ key: String) -> Date { moved(stop[key] as? Date ?? .distantPast) }
            let live = isOtherDay ? [:] : stop

            context.insert(Stop(
                id: id,
                name: stop["name"] as? String ?? "",
                platform: stop["platform"] as? String ?? "",
                weather: "",
                // only the stops of the ridden stretch
                is_selected: first.map { i >= $0 } ?? false && last.map { i <= $0 } ?? false,
                status: live["status"] as? Int ?? 0,
                is_completed: live["is_completed"] as? Bool ?? false,
                is_in_station: live["is_in_station"] as? Bool ?? false,
                dep_delay: live["dep_delay"] as? Int ?? 0,
                arr_delay: live["arr_delay"] as? Int ?? 0,
                dep_time_id: date("dep_time_id"),
                arr_time_id: date("arr_time_id"),
                dep_time_eff: date(isOtherDay ? "dep_time_id" : "dep_time_eff"),
                arr_time_eff: date(isOtherDay ? "arr_time_id" : "arr_time_eff"),
                ref_time: date("ref_time")
            ))
        }
    }
}
