import Foundation
import FoundationModels
import NaturalLanguage
import Observation

/// A train to show in the chat: a saved one, or one looked up by its number.
struct AssistantTrain: Identifiable {
    /// The saved train's.
    let id: UUID
    var isSaved = true
    let logo: String
    let number: String
    let origin: String
    let destination: String
    let departure: Date
    let arrival: Date
    let delay: Int
    let seats: String
}

/// A conversation with the language model on the device.
///
/// The model reads what the person wants and chats. Timetables, fares and delays come from
/// the app's own searches and are shown as they are: a small model copies a date or a price
/// wrong now and then, which nobody buying a ticket should have to notice.
@Observable
final class AssistantChat {
    // MARK: - Types

    struct Message: Identifiable {
        let id = UUID()
        let isMine: Bool
        var text = ""
        var trips: [TripOption] = []
        var trains: [AssistantTrain] = []
        var board: [BoardTrain] = []

        var isEmpty: Bool { text.isEmpty && trips.isEmpty && trains.isEmpty && board.isEmpty }
    }

    // MARK: - Properties

    private(set) var messages: [Message] = []
    /// What is being looked up right now, to show while waiting.
    private(set) var activity: LocalizedStringResource?
    private(set) var isAnswering = false

    /// Finds the person's own trains; set by the screen, which has them.
    @ObservationIgnored var savedTrains: (_ search: String, _ past: Bool) -> [AssistantTrain] = { _, _ in [] }

    @ObservationIgnored private var answering: Task<Void, Never>?
    /// The trip being talked about, which the next message may only change.
    @ObservationIgnored private var trip: AssistantRequest?

    /// Whether this device can run the model, and in the person's language.
    static var isAvailable: Bool {
        SystemLanguageModel.default.isAvailable && SystemLanguageModel.default.supportsLocale()
    }

    /// Also while the model is still being readied, as on a new phone: the onboarding
    /// shows the assistant to whoever is about to have it.
    static var isExpected: Bool {
        isAvailable || SystemLanguageModel.default.availability == .unavailable(.modelNotReady)
    }

    // MARK: - Conversation

    /// Loads the model ahead of the first question.
    func prepare() {
        LanguageModelSession().prewarm()
    }

    func send(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isAnswering else { return }
        messages.append(Message(isMine: true, text: text))
        messages.append(Message(isMine: false))
        isAnswering = true

        answering = Task {
            do {
                let request = try await AssistantRequest.read(text, after: trip)
                if request.kind == .findTrips { trip = request }
                try await answer(request, to: text)
            } catch {
                fail(error)
            }
            activity = nil
            isAnswering = false
        }
    }

    func stop() {
        answering?.cancel()
    }

    func restart() {
        stop()
        messages = []
        trip = nil
    }

    private func answer(_ request: AssistantRequest, to text: String) async throws {
        switch request.kind {
        case .findTrips:
            if let question = Self.question(for: request) { say(question) } else { say(await findTrips(request)) }
        case .departures, .arrivals:
            say(await board(request))
        case .trainStatus:
            if let facts = await trainStatus(request) {
                try await answer(text, from: facts)
            } else {
                say(String(localized: "I can't find train \(request.trainNumber ?? "") today."))
            }
        case .myTrains, .myPastTrains:
            if let facts = myTrains(request) {
                try await answer(text, from: facts)
            } else {
                say(String(localized: "You have no such train saved."))
            }
        case .other:
            try await answer(text, from: "")
        }
    }

    /// Answers from what was looked up, or just chats without. With a number that nobody
    /// gave, the answer is wrong: it is left out, and the trains shown speak for themselves.
    private func answer(_ text: String, from facts: String) async throws {
        try Task.checkCancellation()
        let prompt = (facts.isEmpty ? "" : "Facts:\n\(facts)\n\n") + "Person: \(text)\n\n\(Self.languageNote(for: text))"
        // a new session every time, so a long conversation never outgrows the model
        let answer = try await LanguageModelSession(instructions: Self.instructions)
            .respond(to: prompt, options: GenerationOptions(samplingMode: .greedy)).content
        let known = Set((facts + " " + text).matches(of: #/\d+/#).map(\.output))
        let isFaithful = answer.matches(of: #/\d+/#).allSatisfy { known.contains($0.output) }
        if isFaithful {
            say(answer)
        } else if messages.last?.isEmpty == true {
            say(Self.noAnswer)
        }
    }

    /// What to ask when the message doesn't say enough to search.
    private static func question(for request: AssistantRequest) -> String? {
        if request.from == nil { return String(localized: "Where do you leave from?") }
        if request.to == nil { return String(localized: "Where do you want to go?") }
        if request.outbound == nil { return String(localized: "Which day do you leave?") }
        return nil
    }

    /// Told what language to answer in, or it slips into English after a tool.
    private static func languageNote(for text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        // a few words with city names in them look like any language: lean on the device's
        let own = Locale.current.language.languageCode.map { NLLanguage($0.identifier) }
        recognizer.languageHints = [.italian: 0.4, .english: 0.4].merging(own.map { [$0: 0.8] } ?? [:]) { max($0, $1) }
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage,
              let name = Locale(identifier: "en").localizedString(forLanguageCode: language.rawValue) else { return "" }
        return "Answer in \(name)."
    }

    /// Changes the answer being written.
    private func edit(_ change: (inout Message) -> Void) {
        guard let last = messages.indices.last, !messages[last].isMine else { return }
        change(&messages[last])
    }

    private func say(_ text: String) {
        edit { $0.text = text }
    }

    private static var noAnswer: String { String(localized: "I can't answer that. Try asking in another way.") }

    private func fail(_ error: Error) {
        guard let last = messages.last, !last.isMine, last.isEmpty else { return }
        // stopped by the person, who needs no telling
        if error is CancellationError || Task.isCancelled {
            messages.removeLast()
            return
        }
        print("The assistant failed: \(error)")
        say(Self.noAnswer)
    }

    private static let instructions = """
    You are the assistant of Vagoo, an app for trains in Italy. You answer in one or two short sentences, \
    in plain text without lists or markdown.
    Trains, times, prices and delays come only from the facts you are given. Never make them up.
    Without facts, chat briefly, and say you can find trips and prices, look for cheaper days, \
    follow a train, read a station's timetable and look up the person's own trains.
    """

    // MARK: - Lookups

    /// Shows the trips and says how much other days would save.
    private func findTrips(_ request: AssistantRequest) async -> String {
        activity = "Searching trains and prices…"
        defer { activity = nil }

        guard let outbound = request.outbound, let fromName = request.from, let toName = request.to else { return "" }
        guard let from = await TripFinder.station(named: fromName) else { return Self.unknownStation(fromName) }
        guard let to = await TripFinder.station(named: toName) else { return Self.unknownStation(toName) }

        let search = TripRequest(
            from: from, to: to,
            outbound: outbound, returning: request.returning,
            leaveAfter: request.leaveAfter, returnAfter: request.returnAfter
        )
        var options: [TripOption] = []
        await TripFinder.search(search) { found in
            options += found
            edit { $0.trips = options }
            activity = "Looking for cheaper days…"
        }

        guard !options.isEmpty else { return String(localized: "No trains found. Tickets may not be on sale yet, or Trenitalia isn't answering: try again in a minute.") }
        guard options.first?.kind == .best else { return String(localized: "No trains on those days, but there are some nearby.") }
        guard let saving = options.compactMap(\.saving).max() else { return String(localized: "Nothing cheaper in the days around.") }
        return String(localized: "Moving the dates saves up to \(saving.formatted(.currency(code: "EUR"))).")
    }

    private func trainStatus(_ request: AssistantRequest) async -> String? {
        activity = "Looking for the train…"
        defer { activity = nil }

        let number = request.trainNumber ?? ""
        let trains = await fetchCommonTrainList(number: number)
        guard !trains.isEmpty else { return nil }
        edit { $0.trains = trains.map { Self.train($0) } }
        return trains.map(Self.facts(train:)).joined(separator: "\n")
    }

    private func board(_ request: AssistantRequest) async -> String {
        activity = "Reading the timetable…"
        defer { activity = nil }

        let name = request.station ?? ""
        guard let place = await TripFinder.station(named: name),
              let station = await StationBoardAPI.station(named: place.name) else { return Self.unknownStation(name) }

        let kind: StationBoardKind = request.kind == .arrivals ? .arrivals : .departures
        async let trenitalia = StationBoardAPI.board(kind, at: station.code)
        async let italo = StationBoardAPI.italoBoard(kind, at: station.code)
        let trains = (await trenitalia + italo).sorted { $0.effectiveTime < $1.effectiveTime }.prefix(6)
        edit { $0.board = Array(trains) }

        if trains.isEmpty { return String(localized: "No trains in the next two hours at \(station.name).") }
        return kind == .arrivals ? String(localized: "Arrivals at \(station.name)") : String(localized: "Departures from \(station.name)")
    }

    private func myTrains(_ request: AssistantRequest) -> String? {
        var trains = savedTrains(request.trainNumber ?? request.station ?? "", request.kind == .myPastTrains)
        if let day = request.outbound { trains = trains.filter { Calendar.current.isDate($0.departure, inSameDayAs: day) } }
        guard !trains.isEmpty else { return nil }
        edit { $0.trains = Array(trains.prefix(5)) }

        let lines = trains.prefix(5).map { train in
            "\(train.logo) \(train.number) on \(Self.weekday.string(from: train.departure)), \(Self.run(of: train))"
                + (train.seats.isEmpty ? "" : ", seats: \(train.seats)")
        }
        return "Today is \(Self.weekday.string(from: Date())), \(Self.clock.string(from: Date())). The person's own trains, \(trains.count) in all, already shown as a list:\n" + lines.joined(separator: "\n")
    }

    // MARK: - Facts

    private static func unknownStation(_ name: String) -> String {
        String(localized: "I can't find the station \(name) right now.")
    }

    private static func train(_ info: [String: Any]) -> AssistantTrain {
        let stops = info["stops"] as? [[String: Any]] ?? []
        return AssistantTrain(
            id: UUID(),
            isSaved: false,
            logo: info["logo"] as? String ?? "",
            number: info["number"] as? String ?? "",
            origin: stops.first?["name"] as? String ?? "",
            destination: stops.last?["name"] as? String ?? "",
            departure: stops.first?["dep_time_id"] as? Date ?? .distantPast,
            arrival: stops.last?["arr_time_id"] as? Date ?? .distantPast,
            delay: info["delay"] as? Int ?? 0,
            seats: ""
        )
    }

    private static func facts(train info: [String: Any]) -> String {
        let stops = info["stops"] as? [[String: Any]] ?? []
        let last = stops.last { $0["is_completed"] as? Bool == true }?["name"] as? String
        let issue = info["issue"] as? String ?? ""
        let train = train(info)
        return "\(train.logo) \(train.number), \(run(of: train))"
            + (last.map { ", last stop passed \($0)" } ?? ", not departed yet")
            + (issue.isEmpty ? "" : ". \(issue)")
    }

    /// Where a train goes, at what times and how late.
    private static func run(of train: AssistantTrain) -> String {
        "\(train.origin) \(clock.string(from: train.departure)) to \(train.destination) \(clock.string(from: train.arrival)), "
            + (train.delay > 0 ? "\(train.delay) minutes late" : "on time")
    }

    // MARK: - Dates

    private static let weekday = formatter("EEEE d MMMM")
    private static let clock = formatter("HH:mm")

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}
