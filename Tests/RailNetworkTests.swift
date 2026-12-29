import CoreLocation
import Testing
@testable import Vagoo

/// The tracks found on the phone's own rail network.
struct RailNetworkTests {
    private func place(_ station: String) throws -> CLLocationCoordinate2D {
        let found = try #require(StationLookup.coordinates(for: station))
        return CLLocationCoordinate2D(latitude: found.lat, longitude: found.lon)
    }

    private func track(_ a: String, _ b: String) throws -> [CLLocationCoordinate2D] {
        try #require(RailNetwork.shared.track(from: place(a), to: place(b)))
    }

    private func metres(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private func length(_ track: [CLLocationCoordinate2D]) -> Double {
        zip(track, track.dropFirst()).reduce(0) { $0 + metres($1.0, $1.1) }
    }

    /// The local line by Cancello is shorter, but a train would have to turn back there.
    @Test func beneventoToCasertaDoesNotTurnBackAtCancello() throws {
        let track = try track("benevento", "caserta")
        let cancello = CLLocationCoordinate2D(latitude: 40.9925, longitude: 14.4290)
        #expect(track.allSatisfy { metres($0, cancello) > 3_000 })
        #expect((58_000...66_000).contains(length(track)))
    }

    @Test(arguments: [("foggia", "benevento"), ("bari centrale", "barletta"), ("milano centrale", "bologna centrale"),
                      ("torino porta nuova", "torino lingotto"), ("roma termini", "napoli centrale")])
    func aTrackJoinsItsStationsAndNeverTurnsBack(from: String, to: String) throws {
        let track = try track(from, to), a = try place(from), b = try place(to)
        #expect(metres(track[0], a) < 300)
        #expect(metres(track[track.count - 1], b) < 300)
        #expect(length(track) < metres(a, b) * 1.5)
        for (p, (q, r)) in zip(track, zip(track.dropFirst(), track.dropFirst(2))) where metres(p, q) > 5 && metres(q, r) > 5 {
            let before = atan2(q.latitude - p.latitude, (q.longitude - p.longitude) * cos(q.latitude * .pi / 180))
            let after = atan2(r.latitude - q.latitude, (r.longitude - q.longitude) * cos(q.latitude * .pi / 180))
            #expect(abs(remainder(after - before, 2 * .pi)) < .pi / 2)
        }
    }

    @Test func noLineCrossesTheSea() async throws {
        let legs = await RailNetwork.legs(through: [try place("cagliari"), try place("roma termini")])
        #expect(legs.count == 1)
        #expect(legs.first?.isReal == false)
    }

    /// Cities whose name is also the second one of a minor stop.
    @Test(arguments: [("trento", 46.0725, 11.1195), ("salerno", 40.6754, 14.7727), ("udine", 46.0560, 13.2420)])
    func aCityIsItsMainStation(name: String, latitude: Double, longitude: Double) throws {
        #expect(try metres(place(name), CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) < 1_000)
    }
}
