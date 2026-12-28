import CoreLocation

/// The track from a call to the next one.
nonisolated struct TrackLeg {
    let coordinates: [CLLocationCoordinate2D]
    /// False while the real track is not known: then it is a straight line.
    let isReal: Bool
    /// The real track is still being looked for: the straight line is not drawn meanwhile.
    var isPending = false
    /// Metres from the start to each point.
    private let distances: [Double]

    var length: Double { distances.last ?? 0 }

    init(_ coordinates: [CLLocationCoordinate2D], isReal: Bool) {
        self.coordinates = coordinates
        self.isReal = isReal
        var total = 0.0
        distances = coordinates.indices.map { i in
            if i > 0 { total += Self.metres(from: coordinates[i - 1], to: coordinates[i]).length }
            return total
        }
    }

    func coordinate(at fraction: Double) -> CLLocationCoordinate2D {
        let metres = min(max(fraction, 0), 1) * length
        guard let next = distances.firstIndex(where: { $0 >= metres }), next > 0 else { return coordinates[0] }
        let step = distances[next] - distances[next - 1]
        let share = step > 0 ? (metres - distances[next - 1]) / step : 0
        let a = coordinates[next - 1], b = coordinates[next]
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * share,
                                      longitude: a.longitude + (b.longitude - a.longitude) * share)
    }

    /// The point of the track closest to `place`: how far along it is, how many metres away,
    /// and which way the track runs there, in degrees from north.
    func nearest(to place: CLLocationCoordinate2D) -> (fraction: Double, distance: Double, course: Double) {
        var best = (fraction: 0.0, distance: Double.infinity, course: 0.0)
        for i in coordinates.indices.dropFirst() {
            let step = Self.metres(from: coordinates[i - 1], to: coordinates[i])
            let toPlace = Self.metres(from: coordinates[i - 1], to: place)
            guard step.length > 0 else { continue }
            let share = min(max((toPlace.east * step.east + toPlace.north * step.north) / (step.length * step.length), 0), 1)
            let distance = hypot(toPlace.east - step.east * share, toPlace.north - step.north * share)
            if distance < best.distance {
                let course = atan2(step.east, step.north) * 180 / .pi
                best = ((distances[i - 1] + step.length * share) / length, distance, course)
            }
        }
        return best
    }

    /// Flat, which is right to well under a metre over the few metres between two points.
    private static func metres(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> (east: Double, north: Double, length: Double) {
        let north = (b.latitude - a.latitude) * 111_195
        let east = (b.longitude - a.longitude) * 111_195 * cos(a.latitude * .pi / 180)
        return (east, north, hypot(east, north))
    }
}

/// Where a train is, from its expected times and, for who is aboard, the phone's GPS.
///
/// The times always give an answer: between two calls the train speeds up, runs and slows
/// down. The GPS is trusted only while the phone moves *as the train does*: after it left,
/// along its track, its way, at train speed, and about where the times expect it. So on the
/// way to the station, even on another train, the phone's position is never taken for this
/// train's. What the GPS says also tells how early or late the train runs, and that is kept
/// for when the signal goes, in a tunnel for example.
nonisolated struct TrainEstimator {
    /// A stop the train calls at.
    struct Call: Equatable {
        let arrival: Date
        let departure: Date
    }

    /// A point of the journey: a leg, and how much of it is behind.
    struct Place: Equatable {
        var leg: Int
        var fraction: Double

        /// Legs done, as one number.
        var progress: Double { Double(leg) + fraction }
    }

    private(set) var isAboard = false

    /// How far ahead of its times the train was last seen, in seconds; negative when late.
    private var lead: TimeInterval = 0
    private var leadDate = Date.distantPast
    private var matches = 0
    private var lastFix = Date.distantPast

    /// How near the track counts as on it, in metres.
    private static let corridor = 100.0
    /// Slower than this, a phone could be walking or in traffic (m/s).
    private static let trainSpeed = 8.0
    /// How long what the GPS said is worth more than the times alone.
    private static let leadLife: TimeInterval = 15 * 60

    // MARK: - Estimate

    /// Where the train is now, or `nil` before it leaves the first call and after the last.
    /// `legs` go from each of the `calls` to the next.
    mutating func place(calls: [Call], legs: [TrackLeg], location: CLLocation?, now: Date) -> Place? {
        guard calls.count > 1, legs.count == calls.count - 1, now >= calls[0].departure else {
            self = TrainEstimator()
            return nil
        }

        if let location, isFresh(location, now) {
            let seen = observe(location, calls: calls, legs: legs, now: now)
            if isAboard, var place = seen {
                // on from the last fix at the speed it had, no further than the next call
                let metres = max(location.speed, 0) * max(now.timeIntervalSince(location.timestamp), 0)
                place.fraction = min(place.fraction + metres / max(legs[place.leg].length, 1), 1)
                return place
            }
        }

        let isLeadKnown = now.timeIntervalSince(leadDate) < Self.leadLife
        return Self.expected(calls: calls, at: isLeadKnown ? now.addingTimeInterval(lead) : now)
    }

    /// How fast the train goes at a place, in m/s: by the GPS while it is trusted, otherwise
    /// what the times ask of it there.
    func speed(at place: Place, calls: [Call], legs: [TrackLeg], location: CLLocation?, now: Date) -> Double {
        if isAboard, let location, isFresh(location, now) { return max(location.speed, 0) }
        let run = calls[place.leg + 1].arrival.timeIntervalSince(calls[place.leg].departure)
        guard run > 0 else { return 0 }
        let ramp = Self.ramp(run)
        let time = Self.timeShare(distance: place.fraction, ramp: ramp)
        return legs[place.leg].length / run / (1 - ramp) * min(time / ramp, (1 - time) / ramp, 1)
    }

    /// The call the train stands at, or `nil` while it runs. It is there from its last metres
    /// on, as many calls have the same time for arriving and leaving, until it pulls out.
    func station(at place: Place, legs: [TrackLeg], location: CLLocation?, now: Date) -> Int? {
        let length = legs[place.leg].length
        let done = length * place.fraction, left = length - done
        if left < 150 { return place.leg + 1 }
        if place.fraction == 0 { return place.leg }
        // aboard and still: the platform can be some way from where the map has the station
        guard isAboard, let location, isFresh(location, now),
              location.speed < 1, min(done, left) < 400 else { return nil }
        return done < left ? place.leg : place.leg + 1
    }

    private func isFresh(_ location: CLLocation, _ now: Date) -> Bool { now.timeIntervalSince(location.timestamp) < 15 }

    /// Whether a fix is the train's own; if so, where on the journey it is.
    private mutating func observe(_ location: CLLocation, calls: [Call], legs: [TrackLeg], now: Date) -> Place? {
        let reach = max(Self.corridor, location.horizontalAccuracy)
        // a line can pass twice by the same place: the one about now counts
        let candidates = legs.indices.compactMap { i -> (place: Place, lead: TimeInterval, course: Double)? in
            guard legs[i].isReal else { return nil }
            let nearest = legs[i].nearest(to: location.coordinate)
            guard nearest.distance <= reach else { return nil }
            let place = Place(leg: i, fraction: nearest.fraction)
            return (place, Self.moment(of: place, calls: calls).timeIntervalSince(location.timestamp), nearest.course)
        }
        let seen = candidates.min { abs($0.lead) < abs($1.lead) }

        // each fix is weighed once, however often it is asked about
        guard location.timestamp > lastFix else { return seen?.place }
        lastFix = location.timestamp

        // once aboard, a stop on the line or a growing delay changes nothing
        guard let seen, (0...200).contains(location.horizontalAccuracy), abs(seen.lead) < (isAboard ? 60 : 15) * 60 else {
            isAboard = false
            matches = 0
            return nil
        }
        if !isAboard {
            let turn = abs((location.course - seen.course).truncatingRemainder(dividingBy: 360))
            let isAlongTrack = location.course >= 0 && min(turn, 360 - turn) < 45
            matches = location.speed >= Self.trainSpeed && isAlongTrack ? matches + 1 : 0
            isAboard = matches >= 3
        }
        if isAboard {
            lead = seen.lead
            leadDate = location.timestamp
        }
        return seen.place
    }

    // MARK: - Times

    /// Where the times put the train at a moment.
    static func expected(calls: [Call], at time: Date) -> Place? {
        for i in 1..<calls.count where time < calls[i].arrival {
            let departure = calls[i - 1].departure
            let run = calls[i].arrival.timeIntervalSince(departure)
            // still standing at the call before
            guard time > departure, run > 0 else { return Place(leg: i - 1, fraction: 0) }
            return Place(leg: i - 1, fraction: distanceShare(time: time.timeIntervalSince(departure) / run, ramp: ramp(run)))
        }
        return nil
    }

    /// The other way round: when the times have the train at a place.
    static func moment(of place: Place, calls: [Call]) -> Date {
        let departure = calls[place.leg].departure
        let run = max(calls[place.leg + 1].arrival.timeIntervalSince(departure), 0)
        return departure.addingTimeInterval(run * timeShare(distance: place.fraction, ramp: ramp(run)))
    }

    /// The share of a run spent speeding up, and again slowing down: a minute and a half.
    private static func ramp(_ run: TimeInterval) -> Double { min(90 / max(run, 1), 0.4) }

    /// Speed grows for `ramp`, stays, and falls for `ramp`: how much of the way is done.
    private static func distanceShare(time t: Double, ramp: Double) -> Double {
        let top = 1 / (1 - ramp)
        if t < ramp { return top * t * t / (2 * ramp) }
        if t > 1 - ramp { return 1 - top * (1 - t) * (1 - t) / (2 * ramp) }
        return top * (t - ramp / 2)
    }

    private static func timeShare(distance d: Double, ramp: Double) -> Double {
        let top = 1 / (1 - ramp)
        if d < top * ramp / 2 { return (2 * ramp * d / top).squareRoot() }
        if d > 1 - top * ramp / 2 { return 1 - (2 * ramp * (1 - d) / top).squareRoot() }
        return d / top + ramp / 2
    }
}
