import CoreLocation

/// The rail network of Italy, from OpenStreetMap: `rails.bin`, made by `scripts/rails.py`.
/// It finds the track between two stations on the phone, in a moment and offline.
///
/// A train doesn't turn back in the middle of a line. So every junction has two sides, and who
/// comes in from one leaves by the other. Where it calls it can: every leg is found on its own.
nonisolated struct RailNetwork: Sendable {
    static let shared: RailNetwork = {
        guard let url = Bundle.main.url(forResource: "rails", withExtension: "bin"), let data = try? Data(contentsOf: url) else {
            print("❌ Error: rails.bin not found in bundle")
            return RailNetwork()
        }
        return RailNetwork(data)
    }()

    /// A stretch of track with no junctions on it.
    private struct Track {
        /// Where it starts and ends: the junction twice, plus which of its two sides.
        let start: Int, end: Int
        /// Its points, by their place among all.
        let points: Range<Int>
        let length: Double
        /// What a metre of it costs: 1 on a main line, more where trains rarely go.
        let price: Double
        let south: Double, north: Double, west: Double, east: Double
    }

    /// The place on a track closest to a station.
    private struct Stand {
        let track: Int
        /// The point of the track before it.
        let point: Int
        let coordinate: CLLocationCoordinate2D
        /// Metres from the start of the track.
        let done: Double
        /// Metres from the station.
        let distance: Double
    }

    private var points: [CLLocationCoordinate2D] = []
    private var tracks: [Track] = []
    /// The tracks that leave from every side of every junction.
    private var leaving: [[Int]] = []
    private var junctions: [CLLocationCoordinate2D] = []

    // MARK: - Loading

    /// Reads the file in the background, so the first map finds it ready.
    static func warmUp() {
        Task.detached(priority: .utility) { _ = shared }
    }

    private init() {}

    init(_ data: Data) {
        data.withUnsafeBytes { bytes in
            func number<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> Int {
                Int(T(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: type)))
            }
            let trackCount = number(UInt32.self, at: 12)
            leaving = Array(repeating: [], count: number(UInt32.self, at: 8) * 2)
            junctions = Array(repeating: CLLocationCoordinate2D(), count: leaving.count / 2)
            tracks.reserveCapacity(trackCount)

            var next = 16 + trackCount * 12
            for i in 0..<trackCount {
                let head = 16 + i * 12
                let first = points.count
                var latitude = number(Int32.self, at: next), longitude = number(Int32.self, at: next + 4)
                next += 8
                points.append(Self.coordinate(latitude, longitude))
                for _ in 1..<number(UInt16.self, at: head + 8) {
                    latitude += number(Int16.self, at: next)
                    longitude += number(Int16.self, at: next + 2)
                    next += 4
                    points.append(Self.coordinate(latitude, longitude))
                }

                let track = makeTrack(start: number(UInt32.self, at: head), end: number(UInt32.self, at: head + 4),
                                      points: first..<points.count, price: Double(number(UInt16.self, at: head + 10)) / 16)
                tracks.append(track)
                leaving[track.start].append(i)
                if track.end != track.start { leaving[track.end].append(i) }
                junctions[track.start / 2] = points[first]
                junctions[track.end / 2] = points[points.count - 1]
            }
        }
    }

    private static func coordinate(_ latitude: Int, _ longitude: Int) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: Double(latitude) / 1e5, longitude: Double(longitude) / 1e5)
    }

    private func makeTrack(start: Int, end: Int, points range: Range<Int>, price: Double) -> Track {
        var length = 0.0
        var south = 90.0, north = -90.0, west = 180.0, east = -180.0
        for i in range {
            if i > range.lowerBound { length += Self.metres(from: points[i - 1], to: points[i]).length }
            south = min(south, points[i].latitude)
            north = max(north, points[i].latitude)
            west = min(west, points[i].longitude)
            east = max(east, points[i].longitude)
        }
        return Track(start: start, end: end, points: range, length: length, price: price, south: south, north: north, west: west, east: east)
    }

    // MARK: - Finding

    /// The legs from each coordinate to the next: straight where no line joins them.
    @concurrent static func legs(through stops: [CLLocationCoordinate2D]) async -> [TrackLeg] {
        zip(stops, stops.dropFirst()).map { a, b in
            if let track = shared.track(from: a, to: b), track.count > 1 { return TrackLeg(track, isReal: true) }
            return TrackLeg([a, b], isReal: false)
        }
    }

    /// The track between two stations, or `nil` when no line joins them.
    func track(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> [CLLocationCoordinate2D]? {
        let starts = stands(near: a), ends = stands(near: b)
        guard !starts.isEmpty, !ends.isEmpty else { return nil }

        // the cheapest way so far to leave each junction by each side, and the track it came on
        var costs = [Double](repeating: .infinity, count: leaving.count)
        var cameOn = [Int](repeating: -1, count: leaving.count)
        var queue = Queue()
        func reach(_ side: Int, by track: Int, cost: Double) {
            guard cost < costs[side] else { return }
            costs[side] = cost
            cameOn[side] = track
            // no line is shorter than a straight one: the nearest to the end are tried first
            queue.add(side, at: cost + Self.metres(from: junctions[side / 2], to: b).length)
        }

        var best = (cost: Double.infinity, start: -1, end: -1, side: -1)
        for (i, start) in starts.enumerated() {
            let track = tracks[start.track], cost = Self.walk * start.distance
            reach(track.end ^ 1, by: -1 - i, cost: cost + (track.length - start.done) * track.price)
            reach(track.start ^ 1, by: -1 - i, cost: cost + start.done * track.price)
            for (j, end) in ends.enumerated() where end.track == start.track {
                let whole = cost + abs(end.done - start.done) * track.price + Self.walk * end.distance
                if whole < best.cost { best = (whole, i, j, -1) }
            }
        }

        while let (side, estimate) = queue.next(), estimate < best.cost {
            let cost = costs[side]
            guard estimate <= cost + Self.metres(from: junctions[side / 2], to: b).length + 0.001 else { continue }
            reach(side ^ 1, by: Self.turned, cost: cost + Self.turn)
            for i in leaving[side] {
                let track = tracks[i]
                for (j, end) in ends.enumerated() where end.track == i {
                    let along = track.start == side ? end.done : track.length - end.done
                    let whole = cost + along * track.price + Self.walk * end.distance
                    if whole < best.cost { best = (whole, -1, j, side) }
                }
                reach((track.start == side ? track.end : track.start) ^ 1, by: i, cost: cost + track.length * track.price)
            }
        }
        guard best.end >= 0 else { return nil }
        let end = ends[best.end]
        if best.side < 0 { return stretch(from: starts[best.start], to: end) }

        // back from the end to the start
        var parts = [stretch(from: best.side, to: end)]
        var side = best.side
        while cameOn[side] >= 0 || cameOn[side] == Self.turned {
            if cameOn[side] == Self.turned {
                side ^= 1
                continue
            }
            let track = tracks[cameOn[side]]
            let isForward = track.end == side ^ 1
            parts.append(isForward ? Array(points[track.points]) : points[track.points].reversed())
            side = isForward ? track.start : track.end
        }
        parts.append(stretch(from: side ^ 1, to: starts[-1 - cameOn[side]]).reversed())
        return Array(parts.reversed().joined())
    }

    /// What a metre between a station and its track costs: of the tracks side by side any will
    /// do, a line further off only when it is much better.
    private static let walk = 3.0

    /// What turning back between two calls costs, in metres: only for where there is no other
    /// way, or a very long one, as at Chivasso from Turin to Aosta.
    private static let turn = 30_000.0
    /// In place of the track a side was reached by.
    private static let turned = Int.min

    /// Where a station may stand: on the tracks around it or, with none, on those further off.
    private func stands(near place: CLLocationCoordinate2D) -> [Stand] {
        for reach in [300.0, 2_000] {
            let tall = reach / 111_195, wide = tall / cos(place.latitude * .pi / 180)
            let found = tracks.indices.compactMap { i -> Stand? in
                let track = tracks[i]
                guard place.latitude > track.south - tall, place.latitude < track.north + tall,
                      place.longitude > track.west - wide, place.longitude < track.east + wide else { return nil }
                return stand(near: place, on: i).flatMap { $0.distance <= reach ? $0 : nil }
            }
            if !found.isEmpty { return found }
        }
        return []
    }

    private func stand(near place: CLLocationCoordinate2D, on index: Int) -> Stand? {
        let range = tracks[index].points
        var best: Stand?
        var done = 0.0
        for i in range.dropLast() {
            let a = points[i], b = points[i + 1]
            let step = Self.metres(from: a, to: b), toPlace = Self.metres(from: a, to: place)
            guard step.length > 0 else { continue }
            let share = min(max((toPlace.east * step.east + toPlace.north * step.north) / (step.length * step.length), 0), 1)
            let distance = hypot(toPlace.east - step.east * share, toPlace.north - step.north * share)
            if distance < best?.distance ?? .infinity {
                let coordinate = CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * share,
                                                        longitude: a.longitude + (b.longitude - a.longitude) * share)
                best = Stand(track: index, point: i, coordinate: coordinate, done: done + step.length * share, distance: distance)
            }
            done += step.length
        }
        return best
    }

    // MARK: - Drawing

    /// From the side of a junction to a station on a track that leaves from it.
    private func stretch(from side: Int, to stand: Stand) -> [CLLocationCoordinate2D] {
        let track = tracks[stand.track]
        return track.start == side
            ? points[track.points.lowerBound...stand.point] + [stand.coordinate]
            : points[(stand.point + 1)..<track.points.upperBound].reversed() + [stand.coordinate]
    }

    /// Between two stations on the same track.
    private func stretch(from a: Stand, to b: Stand) -> [CLLocationCoordinate2D] {
        guard a.done <= b.done else { return stretch(from: b, to: a).reversed() }
        return [a.coordinate] + (a.point < b.point ? Array(points[(a.point + 1)...b.point]) : []) + [b.coordinate]
    }

    /// Flat, which is right enough to choose between two ways.
    private static func metres(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> (east: Double, north: Double, length: Double) {
        let north = (b.latitude - a.latitude) * 111_195
        let east = (b.longitude - a.longitude) * 111_195 * cos((a.latitude + b.latitude) / 2 * .pi / 180)
        return (east, north, (east * east + north * north).squareRoot())
    }

    /// The sides still to look at, the most promising first: a binary heap.
    private struct Queue {
        private var items: [(side: Int, cost: Double)] = []

        mutating func add(_ side: Int, at cost: Double) {
            items.append((side, cost))
            var i = items.count - 1
            while i > 0, items[i].cost < items[(i - 1) / 2].cost {
                items.swapAt(i, (i - 1) / 2)
                i = (i - 1) / 2
            }
        }

        mutating func next() -> (side: Int, cost: Double)? {
            guard let first = items.first, let last = items.popLast() else { return nil }
            guard !items.isEmpty else { return first }
            items[0] = last
            var i = 0
            while true {
                var least = i
                for child in [2 * i + 1, 2 * i + 2] where child < items.count && items[child].cost < items[least].cost { least = child }
                if least == i { return first }
                items.swapAt(i, least)
                i = least
            }
        }
    }
}
