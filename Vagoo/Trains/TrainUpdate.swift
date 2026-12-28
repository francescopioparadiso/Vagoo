import Foundation

/// The live state of a saved train: asked to its railway, then written on it.
enum TrainUpdate {
    /// What the railway says of the train, empty when it says nothing.
    nonisolated static func fetch(_ train: Train) async -> [String: Any] {
        switch train.provider {
        case "trenitalia": await TrenitaliaAPI().info(identifier: train.identifier) ?? [:]
        case "italo": await ItaloAPI().info(identifier: train.identifier) ?? [:]
        default: [:]
        }
    }

    /// Writes only the values that changed, so an unchanged refresh doesn't dirty the
    /// context and redraw what observes it.
    ///
    /// - Returns: whether anything changed.
    static func apply(_ info: [String: Any], to train: Train, stops: [Stop]) -> Bool {
        var didChange = false

        func set<Object, Value: Equatable>(_ path: ReferenceWritableKeyPath<Object, Value>, of object: Object, to value: Value) {
            guard object[keyPath: path] != value else { return }
            object[keyPath: path] = value
            didChange = true
        }

        set(\.delay, of: train, to: info["delay"] as? Int ?? 0)
        set(\.direction, of: train, to: info["direction"] as? String ?? "")
        set(\.issue, of: train, to: info["issue"] as? String ?? "")

        let updates = info["stops"] as? [[String: Any]] ?? []
        for stop in stops {
            guard let update = updates.first(where: { $0["name"] as? String == stop.name }) else { continue }
            set(\.platform, of: stop, to: update["platform"] as? String ?? "")
            set(\.status, of: stop, to: update["status"] as? Int ?? 0)
            set(\.is_completed, of: stop, to: update["is_completed"] as? Bool ?? false)
            set(\.is_in_station, of: stop, to: update["is_in_station"] as? Bool ?? false)
            set(\.dep_delay, of: stop, to: update["dep_delay"] as? Int ?? 0)
            set(\.arr_delay, of: stop, to: update["arr_delay"] as? Int ?? 0)
            set(\.dep_time_eff, of: stop, to: update["dep_time_eff"] as? Date ?? .distantPast)
            set(\.arr_time_eff, of: stop, to: update["arr_time_eff"] as? Date ?? .distantPast)
        }

        if didChange { train.last_update_time = info["last_update_time"] as? Date ?? .distantPast }
        return didChange
    }
}
