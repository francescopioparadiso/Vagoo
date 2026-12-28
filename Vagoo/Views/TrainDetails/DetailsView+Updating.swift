import SwiftUI
import CoreData

extension DetailsView {
    /// Applies whatever the clock alone implies about the journey's progress.
    func advanceJourneyLocally() {
        guard TrainProgress.advance(train: train, stops: stops) else { return }
        persist()
        refreshDerivedState()
    }

    /// A journey being looked at off a board is never written down: its context is
    /// never saved, so browsing a timetable costs no disk writes and no iCloud
    /// traffic at all.
    private func persist() {
        guard !isPreview else { return }
        try? viewContext.save()
    }

    func refreshDerivedState() {
        summary = StopSummary.calculate(in: stops)
        routeDistanceKm = distanceBetweenStations(from: summary.first.name, to: summary.last.name)
    }

    func updateTrainDetails() async {
        // Only a run that can still be today's is asked about; an older one keeps what
        // it was last told, completed by the clock in `TrainProgress.advance`.
        guard !isRefreshing, !ScreenshotMode.isActive,
              TrainProgress.canFetch(stops: stops),
              Date().timeIntervalSince(train.last_update_time) >= 25 else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        let todayStops = stops
        let info = await TrainUpdate.fetch(train)
        guard !info.isEmpty, TrainUpdate.apply(info, to: train, stops: todayStops) else { return }

        summary = StopSummary.calculate(in: stops)

        if train.calendarEventIdentifier != nil, let settings = profiles.primary?.calendarSettings {
            await CalendarManager.shared.syncTrainEvent(
                train: train,
                stops: todayStops,
                seats: seats,
                titleFormat: settings.titleFormat,
                calendarIdentifier: settings.calendarIdentifier,
                travelTime: settings.travelTime
            )
        }

        persist()
    }
}
