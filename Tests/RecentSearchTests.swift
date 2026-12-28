import Testing
@testable import Vagoo

/// The recent searches: the newest on top, each only once, and never too many.
struct RecentSearchTests {
    @Test func aRepeatedSearchMovesToTheTop() {
        #expect(RecentSearches.adding("9531", to: ["9631", "9531", "3224"]) == ["9531", "9631", "3224"])
    }

    @Test func onlyTheLastTenAreKept() {
        let numbers = (1...10).map(String.init)
        #expect(RecentSearches.adding("11", to: numbers) == ["11"] + numbers.dropLast())
    }
}
