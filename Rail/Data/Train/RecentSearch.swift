import Foundation

/// A search by stations, kept to be run again: where it left from and where it went.
struct RecentSearch: Codable, Hashable {
    let departure: StationSuggestion
    let arrival: StationSuggestion
}

/// The last searches of one kind, newest first, kept on this device only.
struct RecentSearches<Search: Codable & Hashable> {
    let key: String
    /// What a screenshot shows before any search is made.
    let samples: [Search]

    func load() -> [Search] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let searches = try? JSONDecoder().decode([Search].self, from: data) else {
            return ScreenshotMode.isActive ? samples : []
        }
        return searches
    }

    func save(_ searches: [Search]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(searches), forKey: key)
    }

    /// Puts a search on top, once: the same one run again just moves up.
    static func adding(_ search: Search, to searches: [Search]) -> [Search] {
        Array(([search] + searches.filter { $0 != search }).prefix(10))
    }
}

extension RecentSearches where Search == RecentSearch {
    static var stations: Self { Self(key: "recentSearches", samples: PreviewMockData.recentSearches) }
}

extension RecentSearches where Search == String {
    static var trainNumbers: Self { Self(key: "recentTrainNumbers", samples: ["9631", "9531", "3224"]) }
}
