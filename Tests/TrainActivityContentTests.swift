import Foundation
import Testing

@testable import Vagoo

/// What the Live Activity writes on its chips, and that all of it fits.
@MainActor
struct TrainActivityContentTests {
    private let now = TrainActivitySample.reference

    @Test("A platform the operator has not announced is missing", arguments: ["", " ", "-", "N/A"])
    func missingPlatform(platform: String) {
        #expect(Platform.isMissing(platform))
        #expect(Platform.number(platform) == "-")
    }

    @Test("A platform keeps only its number where there is room for no more", arguments: [
        ("3", "3"), ("12 Ovest", "12"), (" 7 ", "7"), ("I", "I"), ("1TR", "1")
    ])
    func platformNumber(platform: String, number: String) {
        #expect(!Platform.isMissing(platform))
        #expect(Platform.number(platform) == number)
    }

    @Test("A ticket with nothing written on it is not drawn")
    func blankTicket() {
        var state = TrainActivitySample.state(TrainActivitySample.enRoute)
        #expect(state.shownTicket == nil)

        state.ticket = .init(label: "  ", seatID: UUID())
        #expect(state.shownTicket == nil)

        state.ticket = TrainActivitySample.ticket
        #expect(state.shownTicket == TrainActivitySample.ticket)
    }

    @Test("Every situation has two ends, a stop to count to and its name", arguments: TrainActivitySample.all.keys.sorted())
    func everySample(name: String) throws {
        let journey = try #require(TrainActivitySample.all[name])
        let state = try #require(TrainActivityState.resolve(journey, now: now))

        #expect(!state.departure.name.isEmpty)
        #expect(!state.arrival.name.isEmpty)
        #expect(!state.targetName.isEmpty)
        #expect(state.targetDate <= state.journeyEnd)
    }

    @Test("Each stop is announced in turn, down to the last, which then stays")
    func walksThroughEveryStop() throws {
        let state = try #require(TrainActivityState.resolve(TrainActivitySample.notDeparted, now: now))
        // a minute after each of the stops, with the app never opened again
        let names = [61, 121, 201, 321].map { minutes in
            state.advanced(ifStale: true, now: now.addingTimeInterval(TimeInterval(minutes * 60))).state.targetName
        }

        #expect(names == ["Milano Centrale", "Bologna Centrale", "Roma Termini", "Roma Termini"])
    }

    @Test("The longest journey stays inside the system's four kilobytes")
    func fitsTheBudget() throws {
        let legs = (0..<40).map {
            TrainActivitySample.Leg(name: "Villa San Giovanni Marittima \($0)", platform: "12 Ovest", minutes: 10 + $0 * 12)
        }
        let journey = TrainActivitySample.journey(legs)
        let state = TrainActivitySample.state(journey, ticket: TrainActivitySample.ticket)

        let size = try JSONEncoder().encode(state).count + JSONEncoder().encode(TrainActivitySample.attributes).count
        #expect(size < 4096)
    }
}
