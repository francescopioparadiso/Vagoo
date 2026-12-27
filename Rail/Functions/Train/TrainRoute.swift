import Foundation
import CoreLocation

/// The track a train really runs between two stations: OpenStreetMap's rail network,
/// routed by BRouter's `rail` profile. Tracks never change, so each one is fetched once
/// and kept in the caches folder.
actor TrainRouteService {
    static let shared = TrainRouteService()

    /// Latitude and longitude, one after the other, per directed pair of stations.
    private var tracks: [String: [Double]] = [:]
    private var isLoaded = false
    private let fileURL = URL.cachesDirectory.appending(path: "RailTracks.json")

    /// Finds the track from each coordinate to the next, and hands each over with its place
    /// in the order as soon as it is there: the server takes seconds for every one. A pair
    /// with none (offline, or stations not on the same line) is not heard of.
    func findTracks(through stops: [CLLocationCoordinate2D], found: @MainActor @Sendable (Int, [CLLocationCoordinate2D]) -> Void) async {
        load()
        let pairs = Array(zip(stops, stops.dropFirst()))

        // two at a time: the public server drops long legs when it is asked for more
        var missing: [Int] = []
        for start in stride(from: 0, to: pairs.count, by: 2) {
            guard !Task.isCancelled else { return }
            let batch = Array(pairs.indices[start..<min(start + 2, pairs.count)])
            let known = tracks.count
            await withTaskGroup(of: (Int, [CLLocationCoordinate2D]?).self) { group in
                for i in batch {
                    group.addTask { (i, await self.track(from: pairs[i].0, to: pairs[i].1)) }
                }
                for await (i, track) in group {
                    if let track { await found(i, track) } else { missing.append(i) }
                }
            }
            if tracks.count > known { save() }
        }
        // the ones it dropped, once more and on their own
        for i in missing {
            guard !Task.isCancelled else { return }
            guard let track = await track(from: pairs[i].0, to: pairs[i].1) else { continue }
            save()
            await found(i, track)
        }
    }

    private func track(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) async -> [CLLocationCoordinate2D]? {
        if let known = tracks[Self.key(a, b)] { return Self.coordinates(known) }
        if let known = tracks[Self.key(b, a)] { return Self.coordinates(known).reversed() }
        guard let fetched = await Self.fetch(from: a, to: b) else { return nil }
        tracks[Self.key(a, b)] = fetched
        return Self.coordinates(fetched)
    }

    // MARK: - Network

    private struct Response: Decodable {
        struct Feature: Decodable {
            struct Geometry: Decodable { let coordinates: [[Double]] }
            let geometry: Geometry
        }
        let features: [Feature]
    }

    private nonisolated static func fetch(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) async -> [Double]? {
        var components = URLComponents(string: "https://brouter.de/brouter")!
        components.queryItems = [
            URLQueryItem(name: "lonlats", value: "\(a.longitude),\(a.latitude)|\(b.longitude),\(b.latitude)"),
            URLQueryItem(name: "profile", value: "rail"),
            URLQueryItem(name: "alternativeidx", value: "0"),
            URLQueryItem(name: "format", value: "geojson")
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        // a long leg takes the server a quarter of a minute, more when it is busy
        request.timeoutInterval = 60

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let points = try? JSONDecoder().decode(Response.self, from: data).features.first?.geometry.coordinates,
              points.count > 1
        else { return nil }

        // GeoJSON is longitude first
        return points.flatMap { [($0[1] * 1e5).rounded() / 1e5, ($0[0] * 1e5).rounded() / 1e5] }
    }

    // MARK: - Cache

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([String: [Double]].self, from: data) else { return }
        tracks = saved
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private nonisolated static func key(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> String {
        String(format: "%.4f,%.4f>%.4f,%.4f", a.latitude, a.longitude, b.latitude, b.longitude)
    }

    private nonisolated static func coordinates(_ flat: [Double]) -> [CLLocationCoordinate2D] {
        stride(from: 0, to: flat.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: flat[$0], longitude: flat[$0 + 1]) }
    }
}
