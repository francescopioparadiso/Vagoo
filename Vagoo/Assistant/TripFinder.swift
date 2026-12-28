import Foundation

/// What the person asked for: there on one day and, for a round trip, back on another.
struct TripRequest {
    let from: StationSuggestion
    let to: StationSuggestion
    let outbound: Date
    let returning: Date?
    /// Minutes after midnight: nothing leaving before is worth showing.
    var leaveAfter = 0
    var returnAfter = 0
}

/// One answer to a request: the journey there, and the one back if there is one.
struct TripOption: Identifiable {
    enum Kind: Equatable {
        case best
        case cheapest
        /// Cheaper by this much than anything on the dates asked for.
        case otherDates(saving: Double)
    }

    let id = UUID()
    let kind: Kind
    let journeys: [Solution]

    /// nil when either way has no fare.
    var price: Double? { Self.total(journeys) }

    /// What other dates save.
    var saving: Double? {
        if case .otherDates(let saving) = kind, saving > 0 { return saving }
        return nil
    }

    static func total(_ journeys: [Solution]) -> Double? {
        let prices = journeys.compactMap(\.price)
        return prices.count == journeys.count ? prices.reduce(0, +) : nil
    }
}

/// Picks the trips worth proposing. The choice is made here, by plain rules on the real
/// timetables and fares, and never by the language model, which is poor at sums.
enum TripFinder {
    // MARK: - Properties

    /// How many days before and after the dates asked for are searched too.
    private static let flexibleDays = 2
    /// What an hour on the way, or a change, is worth in fare when picking the best.
    private static let pricePerHour = 8.0
    private static let pricePerChange = 4.0

    // MARK: - Stations

    /// The ones already found, which a conversation asks for again and again.
    private static var knownStations: [String: StationSuggestion] = [:]

    /// The station meant by a name, which is often just its city: its main one then.
    static func station(named name: String) async -> StationSuggestion? {
        let key = name.lowercased()
        if let known = knownStations[key] { return known }
        let station = await searchStation(named: name)
        knownStations[key] = station
        return station
    }

    private static func searchStation(named name: String) async -> StationSuggestion? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = italianNames[trimmed.lowercased()] ?? trimmed
        guard query.count >= 2 else { return nil }

        let found = await StationSearch.stations(matching: query)
        if let main = mainStation(of: query, among: found) { return main }
        // the first few of a city can all be bus stops
        return mainStation(of: query, among: await TrenitaliaAPI().stationAutocomplete(name: query + " centrale")) ?? found.first
    }

    private static func mainStation(of query: String, among stations: [StationSuggestion]) -> StationSuggestion? {
        if let exact = stations.first(where: { $0.name.caseInsensitiveCompare(query) == .orderedSame }) { return exact }
        for mark in ["centrale", "termini", "porta nuova"] {
            if let main = stations.first(where: { $0.name.lowercased().contains(mark) }) { return main }
        }
        let first = stations.first { $0.name.lowercased().hasPrefix(query.lowercased()) }
        let isBusStop = ["aeroporto", "ospedale", "bus"].contains { first?.name.lowercased().contains($0) == true }
        return isBusStop ? nil : first
    }

    /// Lefrecce answers "Rome" with Rometta.
    private static let italianNames = [
        "turin": "Torino", "milan": "Milano", "rome": "Roma", "naples": "Napoli", "florence": "Firenze",
        "venice": "Venezia", "genoa": "Genova", "padua": "Padova", "mantua": "Mantova", "syracuse": "Siracusa"
    ]

    // MARK: - Trips

    /// The trips to propose, handed over in two goes: the dates asked for as soon as they
    /// are in, then the cheaper ones around them.
    static func search(_ request: TripRequest, found: ([TripOption]) -> Void) async {
        async let outbound = journeys(request, back: false, shift: 0)
        async let inbound = request.returning == nil ? [] : journeys(request, back: true, shift: 0)
        let asked = (outbound: await outbound, inbound: await inbound)

        let options = options(outbound: asked.outbound, inbound: request.returning == nil ? nil : asked.inbound)
        found(options)

        let shifts = (-flexibleDays...flexibleDays).filter { $0 != 0 }
        let around = await withTaskGroup(of: (Bool, Int, [Solution]).self) { group in
            for shift in shifts {
                group.addTask { (false, shift, await journeys(request, back: false, shift: shift)) }
                if request.returning != nil {
                    group.addTask { (true, shift, await journeys(request, back: true, shift: shift)) }
                }
            }
            var days = (outbound: [0: asked.outbound], inbound: [0: asked.inbound])
            for await (isBack, shift, journeys) in group {
                if isBack { days.inbound[shift] = journeys } else { days.outbound[shift] = journeys }
            }
            return days
        }
        guard !Task.isCancelled else { return }
        found(cheaper(
            outbound: around.outbound,
            inbound: request.returning == nil ? nil : around.inbound,
            than: options.compactMap(\.price).min()
        ))
    }

    /// One way on one day: what leaves late enough, and takes no more than twice the fastest.
    private static func journeys(_ request: TripRequest, back: Bool, shift: Int) async -> [Solution] {
        let calendar = Calendar.current
        guard let asked = back ? request.returning : request.outbound,
              let day = calendar.date(byAdding: .day, value: shift, to: calendar.startOfDay(for: asked)),
              let start = calendar.date(byAdding: .minute, value: back ? request.returnAfter : request.leaveAfter, to: day),
              day >= calendar.startOfDay(for: Date()) else { return [] }

        let (from, to) = back ? (request.to, request.from) : (request.from, request.to)
        let earliest = max(start, Date())
        let leg = JourneyLeg(origin: from.name, destination: to.name, originCode: from.code, destinationCode: to.code, date: earliest)
        // the days around are many, and only their cheapest train matters
        let all = await JourneyService.solutions(for: leg, windowHours: shift == 0 ? 3 : 8).filter { $0.departureTime >= earliest }

        let fastest = all.map(\.durationMinutes).min() ?? 0
        let reasonable = all.filter { $0.durationMinutes <= fastest * 2 }
        // one without a fare is only worth showing when none has one
        let priced = reasonable.filter { $0.price != nil }
        return priced.isEmpty ? reasonable : priced
    }

    /// The best trip and, when it's another one, the cheapest.
    private static func options(outbound: [Solution], inbound: [Solution]?) -> [TripOption] {
        guard let best = trip(outbound, inbound, by: { ($0.price ?? 0) + effort($0) }),
              let cheapest = trip(outbound, inbound, by: { ($0.price ?? 0) + effort($0) / 1000 }) else { return [] }

        var options = [TripOption(kind: .best, journeys: best)]
        if let price = TripOption.total(cheapest), let bestPrice = TripOption.total(best), price <= bestPrice - 1 {
            options.append(TripOption(kind: .cheapest, journeys: cheapest))
        }
        return options
    }

    /// The two cheapest pairs of days, each cheaper than `price`.
    private static func cheaper(outbound: [Int: [Solution]], inbound: [Int: [Solution]]?, than price: Double?) -> [TripOption] {
        var trips: [(moved: Int, price: Double, journeys: [Solution])] = []
        for (shift, there) in outbound {
            for (backShift, back) in inbound.map({ $0.map { ($0.key, Optional($0.value)) } }) ?? [(0, nil)] {
                guard shift != 0 || backShift != 0,
                      let journeys = trip(there, back, by: { ($0.price ?? 0) + effort($0) / 1000 }),
                      let total = TripOption.total(journeys) else { continue }
                trips.append((abs(shift) + abs(backShift), total, journeys))
            }
        }
        // nothing on the dates asked for: the other days are the answer, whatever they cost
        let limit = price.map { $0 - 1 } ?? .infinity
        return trips
            .filter { $0.price <= limit }
            .sorted { ($0.price, $0.moved) < ($1.price, $1.moved) }
            .prefix(2)
            .map { trip in TripOption(kind: .otherDates(saving: price.map { $0 - trip.price } ?? 0), journeys: trip.journeys) }
    }

    /// The lowest-scoring journey there, and the lowest-scoring one back after it.
    private static func trip(_ outbound: [Solution], _ inbound: [Solution]?, by score: (Solution) -> Double) -> [Solution]? {
        guard let there = outbound.min(by: { score($0) < score($1) }) else { return nil }
        guard let inbound else { return [there] }
        guard let back = inbound.filter({ $0.departureTime > there.arrivalTime }).min(by: { score($0) < score($1) }) else { return nil }
        return [there, back]
    }

    private static func effort(_ solution: Solution) -> Double {
        Double(solution.durationMinutes) / 60 * pricePerHour + Double(solution.changeCount) * pricePerChange
    }
}
