import Foundation

/// Finds stations by the words of their name, in whatever order they are written.
///
/// The services only know a name as it is spelled: "Torino Aeroporto" finds Torino
/// Aeroporto Di Caselle, "Aeroporto Torino" finds nothing.
enum StationSearch {
    // MARK: - Search

    /// The stations to buy a ticket for.
    static func stations(matching query: String) async -> [StationSuggestion] {
        await search(query) { await TrenitaliaAPI().stationAutocomplete(name: $0, limit: $1) }
    }

    /// The stations with a timetable, whose service looks only at how a name begins:
    /// what it can't find is looked for among the others, and brought back to its own.
    static func boardStations(matching query: String) async -> [StationSuggestion] {
        let found = await search(query) { name, _ in await StationBoardAPI.stations(matching: name) }
        guard found.isEmpty, !Task.isCancelled else { return found }

        var stations: [StationSuggestion] = []
        for place in await Self.stations(matching: query) {
            guard !Task.isCancelled else { return [] }
            if let station = await StationBoardAPI.station(named: place.name), !stations.contains(where: { $0.code == station.code }) {
                stations.append(station)
            }
        }
        return stations
    }

    /// The name as written first; when it finds nothing, its longest words, one by one,
    /// keeping the stations that have them all.
    private static func search(_ query: String, in service: @escaping (_ name: String, _ limit: Int) async -> [StationSuggestion]) async -> [StationSuggestion] {
        let found = await service(query, 6)
        guard found.isEmpty else { return found }

        // while typing, only once the hand stops
        guard let words = searchWords(of: query), (try? await Task.sleep(for: .milliseconds(250))) != nil else { return [] }
        let longest = words.sorted { $0.count > $1.count }.prefix(2)
        var stations: [StationSuggestion] = []
        for word in longest {
            stations += await service(word, 100).filter { station in !stations.contains { $0.code == station.code } }
        }
        return Array(stations.filter { matches($0.name, words: words) }.prefix(6))
    }

    // MARK: - Words

    /// What tells nothing about which station it is.
    private static let fillers: Set<String> = ["del", "dei", "della", "delle", "stazione", "station"]

    /// The words worth looking for, or `nil` when there is nothing else to try.
    static func searchWords(of query: String) -> [String]? {
        let all = words(of: query)
        let words = all.filter { $0.count > 2 && !fillers.contains($0) }
        return words.isEmpty || all.count == 1 ? nil : words
    }

    /// Whether a name has all the words, each at least begun: "Aerop Tor" is enough. A letter
    /// alone in the name stands for a word, as in "Firenze S. M. Novella".
    static func matches(_ name: String, words: [String]) -> Bool {
        let parts = Self.words(of: name)
        return words.allSatisfy { word in
            parts.contains { $0.hasPrefix(word) || $0.count == 1 && word.hasPrefix($0) }
        }
    }

    private static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}
