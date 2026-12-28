import SwiftUI
import CoreData

extension AddTrainView {
    // MARK: - Search by number

    func fetchTrains() async {
        fetchState = .fetching
        let number = trainNumber
        var results = await fetchCommonTrainList(number: number)

        // Italo's live feed has a train only shortly before it leaves; a run
        // further ahead is read from its booking timetable
        if number.count == 4,
           !results.contains(where: { $0["provider"] as? String == "italo" }),
           let scheduled = await ItaloAPI.scheduledInfo(number: number, on: dateSelected) {
            results.append(scheduled)
        }

        // another number was searched meanwhile
        guard number == trainNumber else { return }

        trainsFetched = Dictionary(uniqueKeysWithValues: results.map { (UUID(), $0) })
        guard !results.isEmpty else {
            fetchState = .failure
            return
        }
        // only a number that exists is worth keeping
        recentNumbers = RecentSearches.adding(number, to: recentNumbers)
        fetchState = .success
    }

    /// The train picked among those with the number searched.
    var selectedTrain: [String: Any] {
        trainID_selected.flatMap { trainsFetched[$0] } ?? [:]
    }

    /// Saves the selected train on the day chosen, with all of its stops.
    func saveTrain() {
        let fetched = selectedTrain
        let id = UUID()

        // the feed answers for today's run: its times move to the day chosen
        let calendar = Calendar.current
        let firstStopTime = stopsFetched.first?["ref_time"] as? Date ?? .distantPast
        let days = abs(calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: dateSelected),
            to: calendar.startOfDay(for: firstStopTime)
        ).day ?? 0)
        let shift = TimeInterval(days) * 86_400

        let provider = fetched["provider"] as? String ?? ""
        let train = Train(
            id: id,
            logo: fetched["logo"] as? String ?? "",
            number: fetched["number"] as? String ?? "",
            identifier: provider == "italo"
                ? trainNumber
                : shiftedIdentifier(fetched["identifier"] as? String ?? "", by: shift),
            provider: provider,
            last_update_time: fetched["last_update_time"] as? Date ?? Date(),
            delay: fetched["delay"] as? Int ?? 0,
            direction: fetched["direction"] as? String ?? "",
            issue: fetched["issue"] as? String ?? ""
        )
        viewContext.insert(train)

        let selectedNames = Set(stopsSelected.compactMap { $0["name"] as? String })
        let stops = stopsFetched.map { stop in
            let name = stop["name"] as? String ?? ""
            func time(_ key: String) -> Date { (stop[key] as? Date ?? .distantPast).addingTimeInterval(shift) }

            return Stop(
                id: id,
                name: name,
                platform: stop["platform"] as? String ?? "",
                weather: "",
                is_selected: selectedNames.contains(name),
                status: stop["status"] as? Int ?? 0,
                is_completed: stop["is_completed"] as? Bool ?? false,
                is_in_station: stop["is_in_station"] as? Bool ?? false,
                dep_delay: stop["dep_delay"] as? Int ?? 0,
                arr_delay: stop["arr_delay"] as? Int ?? 0,
                dep_time_id: time("dep_time_id"),
                arr_time_id: time("arr_time_id"),
                dep_time_eff: time("dep_time_eff"),
                arr_time_eff: time("arr_time_eff"),
                ref_time: time("ref_time")
            )
        }
        stops.forEach { viewContext.insert($0) }
        try? viewContext.save()

        if let settings = profiles.primary?.calendarSettings, settings.autoSyncToCalendar {
            Task {
                await CalendarManager.shared.syncTrainEvent(
                    train: train,
                    stops: stops,
                    seats: [],
                    titleFormat: settings.titleFormat,
                    calendarIdentifier: settings.calendarIdentifier,
                    travelTime: settings.travelTime
                )
            }
        }

        reloadWidgetTimelines()
    }

    /// Trenitalia's identifiers end with the day of the run.
    private func shiftedIdentifier(_ identifier: String, by shift: TimeInterval) -> String {
        let parts = identifier.split(separator: "/").map(String.init)
        let timestamp = Int(TimeInterval(Int(parts.last ?? "") ?? 0) + shift)
        return parts.dropLast().joined(separator: "/") + "/\(timestamp)"
    }

    // MARK: - Search by stations

    func fetchSolutions() async {
        fetchState = .fetching

        let legs = journeyLegs
        guard isMultiLeg else {
            guard let leg = legs.first else {
                fetchState = .failure
                return
            }
            solutionsFetched = await JourneyService.solutions(for: leg)
            fetchState = solutionsFetched.isEmpty ? .failure : .success
            return
        }

        // every leg at once: the later ones are only narrowed down to what's
        // catchable once the train before them is picked
        let results = await withTaskGroup(of: (Int, [Solution]).self) { group in
            for (index, leg) in legs.enumerated() {
                group.addTask { (index, await JourneyService.solutions(for: leg)) }
            }
            var byIndex: [Int: [Solution]] = [:]
            for await (index, solutions) in group { byIndex[index] = solutions }
            return legs.indices.map { byIndex[$0] ?? [] }
        }

        resetLegSelection()
        solutionID_selected = nil
        searchedLegs = legs
        legsFetched = results
        fetchState = results.contains(where: \.isEmpty) ? .failure : .success
    }

    /// Saves the selected solution: each leg becomes its own train, so connected
    /// journeys show with the connection between them, as in TodayView.
    func saveSolution() async {
        defer { isSaving = false }
        guard let solution = selectedSolution else { return }

        // wait for the prefetch started on selection instead of resolving from scratch
        await prefetchTask?.value

        var segments = prefetchedSegments[solution.id] ?? []
        if segments.count != solution.segments.count {
            segments = await SolutionSegmentResolver.resolveAll(solution.trackableSegments)
        }
        JourneyService.save(segments, in: viewContext)
        try? viewContext.save()
        reloadWidgetTimelines()
    }
}
