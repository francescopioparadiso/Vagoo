import Foundation
import CoreData

struct PreparedEmailTrain {
    let prepared: PreparedFavoriteTrain
    let passengers: [EmailContentPassenger]
}

enum EmailTrainService {
    /// How many tickets of a mailbox are looked up at once.
    private static let concurrency = 4

    /// Reads the linked mailboxes for the tickets that arrived since the last time and
    /// adds the train of each one that is not in the app yet, as soon as it is found.
    @MainActor
    static func importNewTrains(profile: UserProfile, viewContext: NSManagedObjectContext) async {
        await forEachMailbox(of: profile) { accountID in
            // a mailbox that fails now may still have tickets left from the last sync
            try? await EmailTicketSyncService.syncAccount(accountID: accountID, profile: profile, viewContext: viewContext)
            await addTrains(accountID: accountID, profile: profile, viewContext: viewContext)
        }
    }

    @MainActor
    static func addTrains(accountID: UUID, profile: UserProfile, viewContext: NSManagedObjectContext) async {
        // today's tickets and the ones still to come
        let tickets = profile.emails.first { $0.id == accountID }?.content
            .filter { $0.isImportEligible && !$0.isSampleTicket } ?? []

        // A few at a time: each waits mostly on the network — the ticket's email,
        // then the train's route — so running them side by side is what saves time.
        await withTaskGroup(of: Void.self) { group in
            for (index, ticket) in tickets.enumerated() {
                if index >= concurrency { await group.next() }
                group.addTask { await addTrain(of: ticket, accountID: accountID, profile: profile, viewContext: viewContext) }
            }
        }
    }

    @MainActor
    private static func addTrain(of ticket: EmailContent, accountID: UUID, profile: UserProfile, viewContext: NSManagedObjectContext) async {
        let addedKeys = profile.emails.first { $0.id == accountID }?.addedKeys ?? []
        let existing = storedTrain(for: ticket, viewContext: viewContext)
        // a train that came from this ticket while its seats could not be read, or one whose
        // ticket was bought after it was added
        let seats = existing.map { storedSeats(of: $0, viewContext: viewContext) } ?? []
        let isNew = !addedKeys.contains(ticket.addedKey)
        let lacksSeats = existing != nil && (existing?.sourceEmailTicketID == ticket.id
            ? !ticket.hasLoadedDetails
            : isNew && (seats.isEmpty || seats.contains { $0.image == nil }))

        if !lacksSeats {
            guard isNew else { return }
            guard existing == nil else {
                profile.markAdded(ticket.addedKey, accountID: accountID)
                return
            }
        }

        // the passengers, their seats and QR codes
        var ticket = ticket
        if !ticket.hasLoadedDetails, let emailIndex = profile.emails.firstIndex(where: { $0.id == accountID }) {
            try? await EmailTicketSyncService.fetchAndSaveTicketDetails(
                for: ticket.id, checkInID: ticket.link, emailIndex: emailIndex, profile: profile, viewContext: viewContext
            )
            ticket = profile.emails.first { $0.id == accountID }?.content.first { $0.id == ticket.id } ?? ticket
        }

        if lacksSeats, let existing {
            if seats.isEmpty {
                addSeats(ticket.passengers, trainID: existing.id, profile: profile, viewContext: viewContext)
            }
            // the website that sold a seat does not always give its code
            for seat in seats where seat.image == nil {
                seat.image = ticket.passengers.first {
                    !$0.qrcode.isEmpty && "\($0.carriage)" == seat.carriage && $0.seat == seat.number
                }?.qrcode
            }
            try? viewContext.save()
            if ticket.hasLoadedDetails { profile.markAdded(ticket.addedKey, accountID: accountID) }
            return
        }

        // looked for again: another mailbox can bring the same train meanwhile
        guard let prepared = await loadTrain(for: ticket),
              storedTrain(for: ticket, viewContext: viewContext) == nil else { return }
        savePreparedTrain(prepared, sourceTicketID: ticket.id, viewContext: viewContext, profile: profile)
        profile.markAdded(ticket.addedKey, accountID: accountID)
    }

    /// The train the app already has for a ticket: the one it was added from, or the same
    /// number leaving on the same day, however it was added.
    @MainActor
    private static func storedTrain(for ticket: EmailContent, viewContext: NSManagedObjectContext) -> Train? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        let trains = ((try? viewContext.all(Train.self)) ?? []).filter { !$0.isJoined }

        return trains.first { $0.sourceEmailTicketID == ticket.id } ?? trains.first { train in
            guard let departure = ticket.departureDate, trainNumbersMatch(train.number, ticket.trainNumber) else { return false }
            let stops = (try? viewContext.all(Stop.self, where: .stops(of: train.id))) ?? []
            return calendar.isDate(StopSummary.calculate(in: stops).first.dep_time_id, inSameDayAs: departure)
        }
    }

    @MainActor
    private static func storedSeats(of train: Train, viewContext: NSManagedObjectContext) -> [Seat] {
        (try? viewContext.all(Seat.self, where: .seats(of: train.id))) ?? []
    }

    static func loadTrain(for ticket: EmailContent) async -> PreparedEmailTrain? {
        if ticket.isItalo { return await loadItaloTrain(for: ticket) }

        let fromStation = ticket.departureStation
        let toStation = ticket.arrivalStation
        guard !ticket.trainNumber.isEmpty, !fromStation.isEmpty, !toStation.isEmpty else { return nil }

        let departureDay = ticket.departureDate ?? Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current

        // Near-term: viaggiatreno may already expose the exact service day.
        let results = await fetchCommonTrainList(number: ticket.trainNumber)
        let matching = results.filter {
            trainContainsSegmentFuzzy(info: $0, from: fromStation, to: toStation)
        }
        if let best = matching.first(where: {
            matchesDepartureDay(info: $0, departureDay: departureDay, fromStation: fromStation, calendar: calendar)
        }) {
            let stations = matchedStationNames(in: best, from: fromStation, to: toStation)
            return PreparedEmailTrain(
                prepared: PreparedFavoriteTrain(info: best, fromStation: stations.from, toStation: stations.to),
                passengers: ticket.passengers
            )
        }

        // Future tickets: lefrecce solutions know the day, but viaggiatreno only has a
        // recent template. Resolve that template and shift dates by dayOffset.
        let departureSuggestions = await TrenitaliaAPI().stationAutocomplete(name: fromStation)
        let arrivalSuggestions = await TrenitaliaAPI().stationAutocomplete(name: toStation)
        guard let departureCode = departureSuggestions.first?.code,
              let arrivalCode = arrivalSuggestions.first?.code else { return nil }

        let solutions = await TrenitaliaAPI().trainSolutions(
            departureLocationId: departureCode,
            arrivalLocationId: arrivalCode,
            departureTime: departureDay
        )

        let bestSegment = solutions
            .flatMap(\.segments)
            .filter {
                trainNumbersMatch($0.number, ticket.trainNumber)
                    && stationsMatch($0.origin, fromStation)
                    && stationsMatch($0.destination, toStation)
            }
            .min(by: {
                abs($0.departureTime.timeIntervalSince(departureDay)) <
                abs($1.departureTime.timeIntervalSince(departureDay))
            })

        guard let segment = bestSegment,
              let resolved = await SolutionSegmentResolver.resolve(segment) else { return nil }

        guard trainContainsSegmentFuzzy(info: resolved.info, from: fromStation, to: toStation)
                || trainContainsSegmentFuzzy(info: resolved.info, from: segment.origin, to: segment.destination)
        else { return nil }

        let shifted = applyDayOffset(
            to: resolved.info,
            dayOffset: resolved.dayOffset,
            targetDeparture: departureDay,
            calendar: calendar
        )
        let stations = matchedStationNames(in: shifted, from: fromStation, to: toStation)
        return PreparedEmailTrain(
            prepared: PreparedFavoriteTrain(
                info: shifted,
                fromStation: stations.from,
                toStation: stations.to
            ),
            passengers: ticket.passengers
        )
    }

    /// An Italo ticket's train. Italo's live feed knows a run only shortly before it
    /// leaves, so the booking site's timetable supplies the stops until then; once the
    /// feed has the run, the app's usual refresh swaps in the live times.
    private static func loadItaloTrain(for ticket: EmailContent) async -> PreparedEmailTrain? {
        guard let departure = ticket.departureDate,
              let from = ItaloAPI.station(emailName: ticket.departureStation),
              let to = ItaloAPI.station(emailName: ticket.arrivalStation) else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current

        var info: [String: Any]?
        if calendar.isDateInToday(departure),
           let live = await ItaloAPI().info(identifier: ticket.trainNumber),
           matchesDepartureDay(info: live, departureDay: departure, fromStation: from.name, calendar: calendar) {
            info = live
        }
        if info == nil {
            info = await ItaloAPI.scheduledInfo(number: ticket.trainNumber, from: from, to: to, on: departure)
        }
        guard let info else { return nil }

        let stations = matchedStationNames(in: info, from: from.name, to: to.name)
        return PreparedEmailTrain(
            prepared: PreparedFavoriteTrain(info: info, fromStation: stations.from, toStation: stations.to),
            passengers: ticket.passengers
        )
    }

    @MainActor
    static func savePreparedTrain(
        _ emailTrain: PreparedEmailTrain,
        sourceTicketID: UUID,
        viewContext: NSManagedObjectContext,
        profile: UserProfile?
    ) {
        let prepared = emailTrain.prepared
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
            issue: info["issue"] as? String ?? "",
            sourceEmailTicketID: sourceTicketID
        )
        viewContext.insert(train)

        let stops = info["stops"] as? [[String: Any]] ?? []
        let names = stops.compactMap { $0["name"] as? String }
        let fromIdx = names.firstIndex(where: { stationsMatch($0, prepared.fromStation) })
        let toIdx = names.firstIndex(where: { stationsMatch($0, prepared.toStation) })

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

        let addedSeats = addSeats(emailTrain.passengers, trainID: id, profile: profile, viewContext: viewContext)
        try? viewContext.save()

        if let profile, profile.calendarSettings.autoSyncToCalendar {
            let settings = profile.calendarSettings
            Task {
                await CalendarManager.shared.syncTrainEvent(
                    train: train,
                    stops: addedStops,
                    seats: addedSeats,
                    titleFormat: settings.titleFormat,
                    calendarIdentifier: settings.calendarIdentifier,
                    travelTime: settings.travelTime
                )
            }
        }

        reloadWidgetTimelines()
    }

    /// A ticket with one passenger is the user's own, so it takes the profile's name.
    @MainActor
    @discardableResult
    static func addSeats(
        _ passengers: [EmailContentPassenger],
        trainID: UUID,
        profile: UserProfile?,
        viewContext: NSManagedObjectContext
    ) -> [Seat] {
        let profileName = profile?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return passengers.map { passenger in
            let seat = Seat(
                id: UUID(),
                trainID: trainID,
                name: passengers.count == 1 && !profileName.isEmpty ? profileName : passenger.name,
                carriage: passenger.carriage == 0 ? "" : "\(passenger.carriage)",
                number: passenger.seat,
                image: passenger.qrcode.isEmpty ? nil : passenger.qrcode
            )
            viewContext.insert(seat)
            return seat
        }
    }

    /// A run of a train moved `dayOffset` days on, as the timetable for that day:
    /// the feed only knows today's run, so it stands in for another day's.
    static func applyDayOffset(
        to info: [String: Any],
        dayOffset: Int,
        targetDeparture: Date,
        calendar: Calendar
    ) -> [String: Any] {
        guard dayOffset != 0 else { return info }

        func offsetDate(_ date: Date) -> Date {
            calendar.date(byAdding: .day, value: dayOffset, to: date) ?? date
        }

        var result = info
        result["delay"] = 0
        result["issue"] = ""
        result["last_update_time"] = offsetDate(info["last_update_time"] as? Date ?? Date())

        if let identifier = info["identifier"] as? String {
            let parts = identifier.split(separator: "/").map(String.init)
            if parts.count >= 3 {
                let targetDay = calendar.startOfDay(for: targetDeparture)
                let timestamp = Int(targetDay.timeIntervalSince1970 * 1000)
                result["identifier"] = parts.dropLast().joined(separator: "/") + "/\(timestamp)"
            }
        }

        let stops = info["stops"] as? [[String: Any]] ?? []
        result["stops"] = stops.map { stop -> [String: Any] in
            var shifted = stop
            let depID = stop["dep_time_id"] as? Date ?? .distantPast
            let arrID = stop["arr_time_id"] as? Date ?? .distantPast
            let ref = stop["ref_time"] as? Date ?? .distantPast
            shifted["status"] = 0
            shifted["is_completed"] = false
            shifted["is_in_station"] = false
            shifted["dep_delay"] = 0
            shifted["arr_delay"] = 0
            shifted["dep_time_id"] = offsetDate(depID)
            shifted["arr_time_id"] = offsetDate(arrID)
            shifted["dep_time_eff"] = offsetDate(depID)
            shifted["arr_time_eff"] = offsetDate(arrID)
            shifted["ref_time"] = offsetDate(ref)
            return shifted
        }
        return result
    }

    private static func matchesDepartureDay(
        info: [String: Any],
        departureDay: Date,
        fromStation: String,
        calendar: Calendar
    ) -> Bool {
        let stops = info["stops"] as? [[String: Any]] ?? []
        guard let stop = stops.first(where: { stationsMatch($0["name"] as? String, fromStation) }),
              let depTime = stop["dep_time_id"] as? Date ?? stop["dep_time_eff"] as? Date else {
            return false
        }
        return calendar.isDate(depTime, inSameDayAs: departureDay)
    }

    private static func trainContainsSegmentFuzzy(info: [String: Any], from: String, to: String) -> Bool {
        let stops = info["stops"] as? [[String: Any]] ?? []
        let names = stops.compactMap { $0["name"] as? String }
        guard let fromIdx = names.firstIndex(where: { stationsMatch($0, from) }),
              let toIdx = names.firstIndex(where: { stationsMatch($0, to) }) else { return false }
        return fromIdx <= toIdx
    }

    private static func matchedStationNames(
        in info: [String: Any],
        from: String,
        to: String
    ) -> (from: String, to: String) {
        let names = (info["stops"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let resolvedFrom = names.first(where: { stationsMatch($0, from) }) ?? from
        let resolvedTo = names.first(where: { stationsMatch($0, to) }) ?? to
        return (resolvedFrom, resolvedTo)
    }

    private static func stationsMatch(_ lhs: String?, _ rhs: String) -> Bool {
        guard let lhs else { return false }
        // letters only: tickets say "Venezia S. Lucia", the live feed "Venezia S.Lucia"
        let a = lhs.lowercased().filter(\.isLetter)
        let b = rhs.lowercased().filter(\.isLetter)
        return a == b || a.contains(b) || b.contains(a)
    }

    private static func trainNumbersMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = lhs.filter(\.isNumber)
        let b = rhs.filter(\.isNumber)
        return !a.isEmpty && a == b
    }
}
