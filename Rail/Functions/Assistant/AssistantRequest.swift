import Foundation
import FoundationModels

/// What a message to the assistant asks for.
///
/// The model on the device is small: left to decide by itself what to look up it forgets
/// dates and makes up places. So it only does two easy things, sorting the message and
/// picking the places out of it. Dates are read by the system's own detector, and
/// whatever the message does not really say is thrown away.
struct AssistantRequest: Equatable {
    // MARK: - Types

    @Generable
    nonisolated enum Kind: String {
        case findTrips, trainStatus, departures, arrivals, myTrains, myPastTrains, other
    }

    @Generable
    nonisolated struct Form {
        @Guide(description: "Where the trip starts, as written in the message")
        let from: String?
        @Guide(description: "Where the trip ends, as written in the message")
        let to: String?
        @Guide(description: "Day of departure, yyyy-MM-dd")
        let date: String?
        @Guide(description: "Day of the return, yyyy-MM-dd, only for a round trip")
        let returnDate: String?
    }

    // MARK: - Properties

    var kind: Kind
    var from: String?
    var to: String?
    var outbound: Date?
    var returning: Date?
    /// Minutes after midnight, 0 when any time will do.
    var leaveAfter = 0
    var returnAfter = 0
    var trainNumber: String?

    // MARK: - Reading

    /// Reads a message, which may only change something of the trip asked for before.
    static func read(_ text: String, after previous: AssistantRequest?, now: Date = Date()) async throws -> AssistantRequest {
        let number = text.firstMatch(of: #/\b\d{3,5}\b/#).map { String($0.0) }
        let isAnswer = previous?.isIncomplete == true
        let options = GenerationOptions(samplingMode: .greedy)

        var kind = Kind.findTrips
        if !isAnswer {
            kind = try await LanguageModelSession(instructions: kindInstructions)
                .respond(to: "\"\(text)\"", generating: Kind.self, options: options).content
        }
        if kind == .trainStatus, number != nil {
            return AssistantRequest(kind: kind, trainNumber: number)
        }
        // "is my train late?"
        let isAboutMine = text.contains(#/\b(mi[oe]i? (prossim[oi] )?tren[oi]|my (next )?trains?)\b/#.ignoresCase())
        if kind == .trainStatus || isAboutMine && [.other, .departures, .arrivals].contains(kind) { kind = .myTrains }
        guard kind != .other else { return AssistantRequest(kind: .other) }

        let trip = kind == .findTrips ? previous : nil
        let form = try await LanguageModelSession(instructions: formInstructions(now: now))
            .respond(to: trip.map { "Previous form: \($0.summary)\nMessage: \"\(text)\"" } ?? "Message: \"\(text)\"", generating: Form.self, options: options).content

        var request = AssistantRequest(kind: kind, from: place(form.from, in: text), to: place(form.to, in: text), trainNumber: number)
        // a single place sometimes ends up in both
        if let only = request.from, only == request.to {
            let isStart = text.range(of: #"\b(da|from)\s+"# + NSRegularExpression.escapedPattern(for: only), options: [.regularExpression, .caseInsensitive]) != nil
            if isStart { request.to = nil } else { request.from = nil }
        }
        if kind == .findTrips {
            request.readDates(in: text, form: form, previous: trip, now: now)
            request.fill(from: trip, isAnswer: isAnswer, text: text)
            // nothing to do with a trip after all
            if request.from == nil, request.to == nil { request.kind = .other }
        } else {
            request.outbound = dates(in: text, now: now).first?.day
            // "che treni ho?" is no place: among one's own trains it comes after "to" or "from"
            if [.myTrains, .myPastTrains].contains(kind) {
                request.from = request.from.flatMap { isAfterPreposition($0, in: text) ? $0 : nil }
                request.to = request.to.flatMap { isAfterPreposition($0, in: text) ? $0 : nil }
            }
            // a board needs its station
            if [.departures, .arrivals].contains(kind), request.station == nil { request.kind = .other }
        }
        return request
    }

    /// The one place a board, or a search among the saved trains, is about.
    var station: String? { from ?? to }

    /// Waiting for the person to say the rest.
    var isIncomplete: Bool { kind == .findTrips && (from == nil || to == nil || outbound == nil) }

    private var summary: String {
        let parts = [
            from.map { "from \($0)" }, to.map { "to \($0)" },
            outbound.map { "date \(Self.isoDay.string(from: $0))" }, returning.map { "returnDate \(Self.isoDay.string(from: $0))" }
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }

    // MARK: - Places

    /// The model answers with a place even when there is none: only one the message names counts.
    private static func place(_ name: String?, in text: String) -> String? {
        guard let name else { return nil }
        let bare = name.replacing(#/^(da|dal|a|per|from|to)\s+/#.ignoresCase(), with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let word = #"\b"# + NSRegularExpression.escapedPattern(for: bare) + #"\b"#
        guard bare.count >= 2, text.range(of: word, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return bare
    }

    private static func isAfterPreposition(_ name: String, in text: String) -> Bool {
        let words = #"\b(da|a|ad|per|di|verso|from|to|for|in|at)\s+"# + NSRegularExpression.escapedPattern(for: name)
        return text.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Takes what the message leaves out from the trip asked for before.
    private mutating func fill(from previous: AssistantRequest?, isAnswer: Bool, text: String) {
        guard let previous else { return }
        // "Torino", said when asked where from
        if isAnswer, let named = station, from == nil || to == nil {
            if previous.from == nil { from = named; to = previous.to } else if previous.to == nil { from = previous.from; to = named }
        }
        // two new places, or a new one with its day, are a new trip, which has its own dates
        let isElsewhere = from.map { $0 != previous.from } ?? false || to.map { $0 != previous.to } ?? false
        let isNewTrip = isElsewhere && !isAnswer && (from != nil && to != nil || outbound != nil)
        from = from ?? previous.from
        to = to ?? previous.to
        guard !isNewTrip else { return }
        outbound = outbound ?? previous.outbound
        returning = returning ?? previous.returning
        if leaveAfter == 0 { leaveAfter = previous.leaveAfter }
        if returnAfter == 0 { returnAfter = previous.returnAfter }
    }

    // MARK: - Dates

    private mutating func readDates(in text: String, form: Form, previous: AssistantRequest?, now: Date) {
        let found = Self.dates(in: text, now: now)
        let back = text.firstMatch(of: #/\b(ritorn|torn|rientr|back|return)/#.ignoresCase())?.range.lowerBound

        if found.count >= 2 {
            (outbound, leaveAfter) = (found[0].day, found[0].minutes)
            (returning, returnAfter) = (found[1].day, found[1].minutes)
        } else if let only = found.first {
            if let back, back < only.position, previous?.outbound != nil {
                (returning, returnAfter) = (only.day, only.minutes)
            } else {
                (outbound, leaveAfter) = (only.day, only.minutes)
                // "ritorno il 16": a bare number the detector doesn't take for a date
                if back != nil { returning = form.returnDate.flatMap(Self.isoDay.date(from:)) }
            }
        } else if previous != nil, text.contains(#/\b(giorn|dopo|prima|settiman|day|week|later|earlier|after|before)/#.ignoresCase()) {
            // "the day after": the model works it out from the previous form
            outbound = form.date.flatMap(Self.isoDay.date(from:))
            if previous?.returning != nil || back != nil { returning = form.returnDate.flatMap(Self.isoDay.date(from:)) }
        }

        // a day already gone is next year's, and the return comes after
        outbound = outbound.map { Self.next($0, from: now) }
        let start = outbound ?? previous?.outbound ?? now
        returning = returning.map { Self.next($0, from: start) }
    }

    /// The days a message names, in order, each with its time in minutes, 0 without one.
    private static func dates(in text: String, now: Date) -> [(day: Date, minutes: Int, position: String.Index)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        let calendar = Calendar.current
        // "by 6 pm" is when to be there, not when to leave
        let isDeadline = text.contains(#/\b(entro|prima delle|arriv|by|before)/#.ignoresCase())

        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).flatMap { match -> [(day: Date, minutes: Int, position: String.Index)] in
            guard let date = match.date, let range = Range(match.range, in: text) else { return [] }
            let time = calendar.dateComponents([.hour, .minute], from: date)
            let minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
            // the detector says noon when there is no time
            let first = (calendar.startOfDay(for: date), isDeadline || minutes == 12 * 60 ? 0 : minutes, range.lowerBound)
            // "from the 20th to the 27th" comes as one date that lasts a week
            guard match.duration >= 24 * 60 * 60 else { return [first] }
            return [first, (calendar.startOfDay(for: date.addingTimeInterval(match.duration)), 0, range.upperBound)]
        }
    }

    /// The first time a day comes from `start` on: a weekday the week after, a date the year after.
    private static func next(_ day: Date, from start: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: start)
        var day = day
        for _ in 0..<3 where day < start {
            let isNear = start.timeIntervalSince(day) < 7 * 24 * 60 * 60 && day >= calendar.startOfDay(for: Date())
            day = calendar.date(byAdding: isNear ? .weekOfYear : .year, value: 1, to: day) ?? day
        }
        return day
    }

    private static let isoDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // MARK: - Instructions

    private static let kindInstructions = """
    You sort the messages people write to a train app in Italy.
    findTrips: going from one place to another, prices, cheaper days, changing the dates of a trip
    trainStatus: a train number and where it is or its delay
    departures: trains leaving one station now
    arrivals: trains arriving at one station now
    myTrains: their own next train, seat or saved trips
    myPastTrains: trips they already took
    other: greetings, thanks, anything else

    Examples:
    "Da Roma a Pisa sabato" findTrips
    "A cheap train to Verona in March" findTrips
    "And one day earlier?" findTrips
    "Dov'è il 9544?" trainStatus
    "Is train 35012 late?" trainStatus
    "Cosa parte da Firenze?" departures
    "Trains arriving in Bologna" arrivals
    "Arrivals in Pisa" arrivals
    "When do I leave?" myTrains
    "Dove sono seduto?" myTrains
    "Che treni ho per Genova?" myTrains
    "Qual è il mio posto?" myTrains
    "Dove sono andato quest'anno?" myPastTrains
    "Ciao" other
    "Cosa puoi fare?" other
    "Perfect, thank you" other
    """

    private static func formInstructions(now: Date) -> String {
        """
        You pick the places and days out of a message to a train app. Leave out what the message does not say.
        Today is \(isoDay.string(from: now)).
        If the message only changes the previous form, start from its dates.

        Examples:
        "Da Roma a Pisa il 3 marzo" from Roma, to Pisa
        "Voglio andare a Verona" to Verona, no from
        "A train to Venice" to Venice, no from
        "Parto da Napoli" from Napoli, no to
        "Milano Torino domani" from Milano, to Torino
        """
    }
}
