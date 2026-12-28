import CoreLocation
import Testing
@testable import Vagoo

@Suite("Train position")
struct TrainPositionTests {
    /// Three calls ten minutes and about 20 km apart, on a line that runs due north.
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let legs = [
        TrackLeg([point(44.0), point(44.09), point(44.18)], isReal: true),
        TrackLeg([point(44.18), point(44.36)], isReal: true)
    ]
    private var calls: [TrainEstimator.Call] {
        [.init(arrival: start, departure: start),
         .init(arrival: start + 600, departure: start + 660),
         .init(arrival: start + 1260, departure: start + 1260)]
    }

    private static func point(_ latitude: Double, _ longitude: Double = 7.7) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private func fix(_ latitude: Double, _ longitude: Double = 7.7, course: Double = 0, speed: Double = 33, at date: Date) -> CLLocation {
        CLLocation(coordinate: Self.point(latitude, longitude), altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10,
                   course: course, speed: speed, timestamp: date)
    }

    /// Rides for `seconds` from a moment and a latitude, one fix a second.
    private func ride(_ estimator: inout TrainEstimator, from latitude: Double, at date: Date, seconds: Int,
                      longitude: Double = 7.7, course: Double = 0, speed: Double = 33) -> TrainEstimator.Place? {
        var place: TrainEstimator.Place?
        for i in 0..<seconds {
            let step = Double(i) * speed / 111_195 * (course == 180 ? -1 : 1)
            let now = date + Double(i)
            place = estimator.place(calls: calls, legs: legs, location: fix(latitude + step, longitude, course: course, speed: speed, at: now), now: now)
        }
        return place
    }

    // MARK: - Times alone

    @Test("Nowhere before departure and after arrival")
    func outsideTheJourney() {
        var estimator = TrainEstimator()
        let before = estimator.place(calls: calls, legs: legs, location: nil, now: start - 1)
        #expect(before == nil)
        let after = estimator.place(calls: calls, legs: legs, location: nil, now: start + 1261)
        #expect(after == nil)
    }

    @Test("Half the time is half the way, and it stands at the stations")
    func followsTheTimes() throws {
        var estimator = TrainEstimator()
        let halfFound = estimator.place(calls: calls, legs: legs, location: nil, now: start + 300)
        let half = try #require(halfFound)
        #expect(half.leg == 0 && abs(half.fraction - 0.5) < 0.001)
        let found = estimator.place(calls: calls, legs: legs, location: nil, now: start + 630)
        #expect(found == .init(leg: 1, fraction: 0))
        // it pulls out slowly
        let soonFound = estimator.place(calls: calls, legs: legs, location: nil, now: start + 30)
        let soon = try #require(soonFound)
        #expect(soon.fraction > 0 && soon.fraction < 0.05)
    }

    @Test("A place and its moment agree")
    func momentsAndPlaces() throws {
        for seconds in stride(from: 5.0, to: 600, by: 35) {
            let place = try #require(TrainEstimator.expected(calls: calls, at: start + seconds))
            #expect(abs(TrainEstimator.moment(of: place, calls: calls).timeIntervalSince(start) - seconds) < 0.01)
        }
    }

    @Test("The speed is none at a station, covers the leg in its time, and is the phone's once aboard")
    func speed() throws {
        var estimator = TrainEstimator()
        func speed(at seconds: Double) throws -> Double {
            let place = try #require(TrainEstimator.expected(calls: calls, at: start + seconds))
            return estimator.speed(at: place, calls: calls, legs: legs, location: nil, now: start + seconds)
        }
        #expect(try speed(at: 630) == 0)
        // second by second, it adds up to the length of the leg
        let metres = try (0..<600).reduce(0.0) { try $0 + speed(at: Double($1) + 0.5) }
        #expect(abs(metres - legs[0].length) < legs[0].length * 0.01)

        let placeFound = ride(&estimator, from: 44.045, at: start + 300, seconds: 5, speed: 40)
        let place = try #require(placeFound)
        let now = start + 304
        #expect(estimator.speed(at: place, calls: calls, legs: legs, location: fix(44.05, speed: 40, at: now), now: now) == 40)
    }

    @Test("At a station from its last metres until it pulls out, then on its way")
    func station() throws {
        let estimator = TrainEstimator()
        func station(at seconds: Double) throws -> Int? {
            let place = try #require(TrainEstimator.expected(calls: calls, at: start + seconds))
            return estimator.station(at: place, legs: legs, location: nil, now: start + seconds)
        }
        #expect(try station(at: 300) == nil)
        #expect(try station(at: 550) == nil)
        #expect(try station(at: 598) == 1)
        #expect(try station(at: 630) == 1)
        #expect(try station(at: 662) == nil)
        #expect(try station(at: 1258) == 2)
    }

    // MARK: - GPS

    @Test("Aboard, it is at the station while still near it, and not when held up on the line")
    func standsAboard() throws {
        var estimator = TrainEstimator()
        func station(_ latitude: Double, speed: Double, at seconds: Double) throws -> Int? {
            let now = start + seconds, location = fix(latitude, speed: speed, at: now)
            let found = estimator.place(calls: calls, legs: legs, location: location, now: now)
            return estimator.station(at: try #require(found), legs: legs, location: location, now: now)
        }
        _ = ride(&estimator, from: 44.09, at: start + 300, seconds: 5)
        #expect(try station(44.12, speed: 0, at: 400) == nil)
        #expect(try station(44.177, speed: 10, at: 590) == nil)
        #expect(try station(44.177, speed: 0, at: 600) == 1)
        #expect(try station(44.182, speed: 0, at: 700) == 1)
        #expect(try station(44.182, speed: 10, at: 702) == nil)
    }

    @Test("Aboard a late train, it is where the phone is, and a tunnel keeps the delay")
    func aboard() throws {
        var estimator = TrainEstimator()
        // five minutes in it should be half way: it is only a quarter
        let placeFound = ride(&estimator, from: 44.045, at: start + 300, seconds: 5)
        let place = try #require(placeFound)
        #expect(estimator.isAboard)
        #expect(abs(place.fraction - 0.25) < 0.02)
        // no signal for two minutes: still behind the times
        let darkFound = estimator.place(calls: calls, legs: legs, location: nil, now: start + 424)
        let dark = try #require(darkFound)
        let onTime = try #require(TrainEstimator.expected(calls: calls, at: start + 424))
        #expect(dark.fraction > place.fraction && dark.progress < onTime.progress - 0.15)
    }

    @Test("Not taken for the train", arguments: [
        (44.09, 7.75, 0.0, 33.0, 300.0),   // along the line, 4 km away: a motorway
        (44.09, 7.7, 180.0, 33.0, 300.0),  // on the line the other way: another train
        (44.09, 7.7, 0.0, 0.0, 300.0),     // still, at home beside the line
        (44.35, 7.7, 0.0, 33.0, 60.0)      // on the line, far ahead of where the train can be
    ])
    func notAboard(latitude: Double, longitude: Double, course: Double, speed: Double, seconds: Double) throws {
        var estimator = TrainEstimator()
        let placeFound = ride(&estimator, from: latitude, at: start + seconds, seconds: 6, longitude: longitude, course: course, speed: speed)
        let place = try #require(placeFound)
        #expect(!estimator.isAboard)
        #expect(place == TrainEstimator.expected(calls: calls, at: start + seconds + 5))
    }

    @Test("On the way to the station, before the train leaves, nothing is shown")
    func beforeDeparture() {
        var estimator = TrainEstimator()
        let found = ride(&estimator, from: 44.01, at: start - 600, seconds: 6)
        #expect(found == nil)
        #expect(!estimator.isAboard)
    }

    @Test("Aboard, a stop on the line does not end it; leaving the line does")
    func stopsAndLeaves() {
        var estimator = TrainEstimator()
        _ = ride(&estimator, from: 44.09, at: start + 300, seconds: 5)
        _ = ride(&estimator, from: 44.092, at: start + 305, seconds: 5, speed: 0)
        #expect(estimator.isAboard)
        _ = ride(&estimator, from: 44.092, at: start + 310, seconds: 2, longitude: 7.71)
        #expect(!estimator.isAboard)
    }
}
