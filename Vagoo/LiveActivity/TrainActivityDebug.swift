#if DEBUG
import ActivityKit
import Foundation
import os

/// Puts a made-up journey on the Lock Screen and in the island as the app launches, so
/// what they draw can be looked at without waiting for a real train.
///
/// - `-rail-test-activity delayed` starts one of `TrainActivitySample.all`; any other
///   word starts `notDeparted`.
/// - `-rail-test-delay 20` books it to start in twenty seconds instead, the way a real
///   journey is booked, to see it arrive with Vagoo closed.
/// - `-rail-test-no-seat YES` leaves the seat out.
/// - `-rail-test-keep YES` leaves the last one up: with two, the island goes minimal.
@MainActor
enum TrainActivityDebug {
    private static let logger = Logger(subsystem: "com.francescoparadis.Rail", category: "LiveActivity")
    private static let defaults = UserDefaults.standard

    static var isLaunchTestRequested: Bool { defaults.string(forKey: "rail-test-activity") != nil }

    static func startTestActivity() async {
        // The last run's go first, so repeated launches do not pile up and tip the
        // island into its multiple-activity presentation.
        if !defaults.bool(forKey: "rail-test-keep") { await TrainActivityManager.shared.endAll() }

        let name = defaults.string(forKey: "rail-test-activity") ?? ""
        let journey = TrainActivitySample.all[name] ?? TrainActivitySample.notDeparted
        let state = TrainActivitySample.state(journey, ticket: defaults.bool(forKey: "rail-test-no-seat") ? nil : TrainActivitySample.ticket)
        // Its id matches nothing in the store, so a tap falls back to the main screen.
        let attributes = TrainActivityAttributes(
            logo: journey.logo,
            number: journey.number,
            departureName: state.departure.name,
            arrivalName: state.arrival.name,
            trainID: TrainActivitySample.attributes.trainID
        )
        let content = ActivityContent(state: state, staleDate: state.targetDate)
        let delay = defaults.double(forKey: "rail-test-delay")

        do {
            if delay > 0 {
                _ = try Activity.request(
                    attributes: attributes, content: content, pushType: nil, style: .standard,
                    alertConfiguration: TrainActivityManager.alertConfiguration(for: attributes),
                    start: Date().addingTimeInterval(delay)
                )
            } else {
                _ = try Activity.request(attributes: attributes, content: content, pushType: nil, style: .standard)
            }
        } catch {
            logger.error("Test live journey refused: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
