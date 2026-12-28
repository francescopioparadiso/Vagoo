import SwiftUI
import CoreData
import CoreLocation
import WidgetKit
import StoreKit

struct TodayView: View {
    // MARK: - Properties

    @Environment(\.requestReview) var requestReview
    @Environment(\.scenePhase) private var scenePhase

    @Binding var ticketTrainID: UUID?
    @Binding var ticketSeatID: UUID?
    @Binding var showTicketView: Bool
    @Binding var searchText: String
    @Environment(\.sidebarBackground) private var sidebarBackground
    @Binding var navigationPath: [Train]
    var isActive: Bool = true

    /// A clock for previews and screenshots. The mock journeys are staged around a
    /// particular moment, and the list only tells that story if it agrees.
    var previewNow: Date? = nil

    @Environment(\.managedObjectContext) private var viewContext
    @Stored private var trains: [Train]
    @Stored private var stops: [Stop]
    @Stored private var seats: [Seat]
    @Stored private var profiles: [UserProfile]
    @Stored private var passes: [Pass]

    @State private var isUpdating = false
    @State private var manualRefreshCounter = 0
    @State private var rowItems: [TrainRowItem] = []
    @State private var listNow = Date()
    @State private var stopsByTrain: [UUID: [Stop]] = [:]
    @State private var refreshTask: Task<Void, Never>?
    /// Whether the mailboxes are being read. Always on in the screenshot that shows it.
    @State private var isFetchingTrains = ScreenshotMode.isReadingMailboxes
    @State private var hasStartedFetch = false
    @AppStorage(Onboarding.doneKey) private var isOnboarded = false
    /// Journeys broken out into their trains; every other one stays folded.
    @State private var expandedJourneys: Set<UUID> = []

    private static let minUpdateInterval: TimeInterval = 25

    // MARK: - Computed

    private var filteredRowItems: [TrainRowItem] {
        rowItems.filter { TrainListBuilder.matches($0, searchText: searchText) }
    }

    /// What the list draws: a train on its own, a journey folded into one row, or a
    /// broken-out journey's trains one after the other.
    private var rowEntries: [TodayRowEntry] {
        TrainListBuilder.journeys(in: filteredRowItems).flatMap { legs -> [TodayRowEntry] in
            guard legs.count > 1, let journeyID = legs.first?.train.journeyID else {
                return legs.map { TodayRowEntry(item: $0, trains: [$0]) }
            }
            guard !expandedJourneys.contains(journeyID) else {
                return legs.enumerated().map { index, leg in
                    TodayRowEntry(item: leg, trains: [leg], journeyID: index == 0 ? journeyID : nil, isExpanded: true)
                }
            }
            return [TodayRowEntry(
                item: TrainListBuilder.collapsed(legs, now: listNow),
                trains: legs,
                journeyID: journeyID,
                headerTrain: legs[0].train,
                extraCount: legs.count - 1
            )]
        }
    }

    // MARK: - Body

    var body: some View {
        let entries = rowEntries

        Group {
            if entries.isEmpty, !isFetchingTrains {
                // scrolls, so it can be pulled down like the list
                ScrollView {
                    EmptyTrains(
                        title: "No ongoing journeys",
                        description: "Add a new journey by tapping the button below.",
                        search: rowItems.isEmpty ? nil : searchText
                    )
                    .containerRelativeFrame([.horizontal, .vertical])
                }
            } else {
                List {
                    if isFetchingTrains {
                        Section {
                            EmailFetchingNewestIndicator(title: "Fetching newest trains…")
                                .frame(maxWidth: .infinity)
                                .listRowBackground(Color.clear)
                        }
                    }

                    // A section of their own: without it the row above makes the list draw
                    // every train twice for a moment, the old ones fading over the new.
                    Section {
                        ForEach(entries) { entry in
                            TodayTrainRow(
                                item: entry.item,
                                now: listNow,
                                manualRefreshCounter: manualRefreshCounter,
                                isFirst: entry.id == entries.first?.id,
                                isLast: entry.id == entries.last?.id,
                                headerTrain: entry.headerTrain,
                                extraCount: entry.extraCount,
                                isExpanded: entry.isExpanded,
                                onToggleExpanded: entry.journeyID.map { id in { toggleJourney(id) } }
                            )
                            .equatable()
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(trainRowBackground(isSelected: sidebarBackground != nil && navigationPath.last?.id == entry.item.train.id))

                            // The layover under a connected train is a row of its own, so the
                            // selected train's background ends above it.
                            if let connection = entry.item.connection {
                                ConnectionDivider(minutes: connection.totalMinutes)
                                    .padding(.horizontal, 12)
                                    .listRowInsets(EdgeInsets())
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(trainRowBackground(isSelected: false))
                                    .deleteDisabled(true)
                            }
                        }
                        .onDelete(perform: deleteTodayTrains)
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
                .scrollIndicators(.hidden)
                .listStyle(.insetGrouped)
                // lets the layover row be as thin as its line
                .environment(\.defaultMinListRowHeight, 1)
                .scrollContentBackground(sidebarBackground == nil ? .automatic : .hidden)
            }
        }
        .refreshable {
            refreshRowItems()
            JourneySharing.shared.sync()
            let update = Task { await updateTodayTrains(isManual: true) }
            // with a mailbox to read, its row in the list takes over from the spinner
            if profiles.primary?.hasMailbox == true {
                Task {
                    // once it is gone: both at the same time make the list jump
                    try? await Task.sleep(for: .seconds(0.4))
                    await fetchNewTrains()
                }
            } else {
                await update.value
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            ReviewManager.shared.requestReviewIfAppropriate(action: requestReview)
            if rowItems.isEmpty {
                refreshRowItems()
            }
        }
        // Once per launch, not each time a journey is closed; the first time, after the
        // onboarding, which may have just added the mailbox.
        .onChange(of: isOnboarded, initial: true) {
            guard isOnboarded, !hasStartedFetch, !ScreenshotMode.isActive else { return }
            hasStartedFetch = true
            Task { await fetchNewTrains() }
        }
        .onChange(of: ticketTrainID) { _, newID in
            // Outside the list on purpose: attached to it, a journey arriving while
            // the list was still empty — the first one added from a board — had
            // nothing listening, and the push was dropped.
            guard let id = newID, let train = trains.first(where: { $0.id == id }) else { return }
            if navigationPath.last?.id != train.id {
                navigationPath.append(train)
            }
            ticketTrainID = nil
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the front is the only chance the Live Activities get to
            // move on: the next stop, the countdown's target and the middle row are
            // all recomputed here, and a journey that ended while the app was away
            // is taken down. It also picks up anything that drifted while Vagoo was
            // not running, which with no server is the whole story.
            guard phase == .active else { return }
            JourneySharing.shared.sync()
            refreshRowItems()
            syncJourneyState()
        }
        .onChange(of: trains.count) { _, _ in
            scheduleRefreshRowItems()
            syncJourneyState()
        }
        .onChange(of: stops.count) { _, _ in scheduleRefreshRowItems() }
        .onChange(of: passes.count) { _, _ in syncJourneyState() }
        // A passenger's seat is drawn on the Lock Screen, so adding one, removing one
        // and correcting one all have to reach it. The count alone missed the last.
        .onChange(of: seatSignature) { _, _ in syncJourneyState() }
        .onChange(of: profiles.primary?.notificationSettings) { _, _ in syncJourneyState() }
        .task(id: isActive) {
            guard isActive else { return }
            refreshRowItems()
            await updateTodayTrains()
            syncJourneyState()

            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { break }
                JourneySharing.shared.sync()
                await updateTodayTrains()
                // A leg finishing is what hands the Lock Screen to whichever train
                // is next, and that only happens here: nothing else touches the
                // Live Activities while the app just sits open on this list.
                syncJourneyState()
            }
        }
        // the lines of the maps, ready before a journey is opened
        .task(id: Set(rowItems.map(\.id))) {
            guard !ScreenshotMode.isActive, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            await TrainRouteService.shared.prepare(rowItems.map(route))
        }
        .task(id: isActive) {
            guard isActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if Task.isCancelled { break }
                listNow = previewNow ?? Date()
            }
        }
    }

    // MARK: - Actions

    private func toggleJourney(_ id: UUID) {
        HapticFeedback.select()
        withAnimation(.smooth) {
            if expandedJourneys.remove(id) == nil { expandedJourneys.insert(id) }
        }
    }

    private func scheduleRefreshRowItems() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { refreshRowItems() }
        }
    }

    /// Reads the linked mailboxes for new tickets; each train shows up in the list as
    /// soon as it is saved.
    private func fetchNewTrains() async {
        // with a made-up clock the mailboxes are made up too
        guard let profile = profiles.primary, profile.hasMailbox, !isFetchingTrains, previewNow == nil else { return }
        withAnimation { isFetchingTrains = true }
        if ScreenshotMode.isActive {
            await PreviewMockData.findTrain(in: viewContext)
        } else {
            await EmailTrainService.importNewTrains(profile: profile, viewContext: viewContext)
        }
        withAnimation { isFetchingTrains = false }
    }

    /// What the Lock Screen shows of the seats, cheap to compare. The QR images are
    /// left out on purpose: reading them would load every one on each pass.
    private var seatSignature: [String] {
        seats.map { "\($0.id)|\($0.trainID)|\($0.carriage)|\($0.number)" }
    }

    /// Rebuilds everything the journeys have promised elsewhere on the device: the
    /// pending alerts, and the Live Activities on the Lock Screen. Both are rebuilt
    /// from the times now in the store, so a delay picked up by a refresh drags them
    /// both along with it.
    ///
    /// They go together on purpose. The alert is the fallback for a device where
    /// Live Activities are off or were refused, so the two must never be scheduled
    /// from different readings of the same journey.
    ///
    /// Alerts are local to a device, so this also runs when iCloud brings the
    /// preferences over from another one — including a switch turned off there,
    /// which clears them here.
    private func syncJourneyState() {
        guard !ScreenshotMode.isActive else { return }
        // someone else's train is only followed in the list
        let currentTrains = trains.filter { !$0.isJoined }
        let currentStops = stops
        let currentPasses = passes
        let currentSeats = seats
        let settings = profiles.primary?.resolvedNotificationSettings

        Task {
            if let settings {
                await NotificationManager.shared.syncAlerts(
                    trains: currentTrains,
                    stops: currentStops,
                    passes: currentPasses,
                    settings: settings
                )
            }

            await TrainActivityManager.shared.sync(
                trains: currentTrains,
                stops: currentStops,
                seats: currentSeats
            )
        }
    }

    /// Where a journey's map draws its line: the stops it calls at, from its own first to its last.
    private func route(of item: TrainRowItem) -> [CLLocationCoordinate2D] {
        item.trainStops
            .filter { $0.is_selected && $0.status != 3 }
            .sorted { $0.ref_time < $1.ref_time }
            .compactMap { StationLookup.coordinates(for: $0.name) }
            .map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    private func refreshRowItems() {
        listNow = previewNow ?? Date()
        stopsByTrain = Dictionary(grouping: stops, by: \.id)
        rowItems = TrainListBuilder.todayItems(trains: trains, stops: stops, now: listNow)
    }

    private func deleteTodayTrains(at offsets: IndexSet) {
        // a folded journey goes as a whole, every train in it
        let entries = rowEntries
        let items = offsets.flatMap { entries[$0].trains }
        // Out of the list first, and in one go: the queries still have a deleted train for
        // a moment, and with them the row would come back and then go with a jump.
        let deleted = Set(items.map(\.train.id))
        withAnimation {
            rowItems = TrainListBuilder.todayItems(
                trains: trains.filter { !deleted.contains($0.id) },
                stops: stops.filter { !deleted.contains($0.id) },
                now: listNow
            )
        }
        for item in items {
            let trainID = item.train.id
            Task {
                await CalendarManager.shared.removeTrainEvent(train: item.train)
            }
            // Ended by id rather than left to the rebuild below: by then the train
            // is out of the store and there is nothing left to match it against.
            Task { await TrainActivityManager.shared.end(tripID: trainID) }

            // the people following it lose it too, or this person stops following it
            if item.train.isJoined {
                JourneySharing.shared.leave(trainID)
            } else {
                JourneySharing.shared.end(trainID)
            }

            let relatedStops = stops.filter { $0.id == item.train.id }
            relatedStops.forEach { viewContext.delete($0) }
            viewContext.delete(item.train)
        }
    }

    @MainActor
    private func updateTodayTrains(isManual: Bool = false) async {
        // the screenshot data is invented: asking the network would overwrite it
        guard !isUpdating, !ScreenshotMode.isActive else { return }
        isUpdating = true
        defer { isUpdating = false }

        let trainsToUpdate = rowItems.map(\.train)
        let currentStopsByTrain = stopsByTrain
        let calendarSettings = profiles.primary?.calendarSettings
        let allSeats = seats

        // Move the journey on from the times already stored before asking the
        // network for anything: with no connection this is the only thing that
        // keeps the list live, and a successful refresh overwrites it below.
        var didChange = trainsToUpdate.reduce(false) { changed, train in
            TrainProgress.advance(train: train, stops: currentStopsByTrain[train.id] ?? [])
                || changed
        }
        await withTaskGroup(of: Bool.self) { group in
            for train in trainsToUpdate {
                let trainStops = currentStopsByTrain[train.id] ?? []
                guard TrainProgress.canFetch(stops: trainStops) else { continue }

                if !isManual, Date().timeIntervalSince(train.last_update_time) < Self.minUpdateInterval {
                    continue
                }

                group.addTask {
                    let info = await TrainUpdate.fetch(train)
                    return await MainActor.run {
                        guard !info.isEmpty else { return false }
                        let trainChanged = TrainUpdate.apply(info, to: train, stops: trainStops)

                        if train.calendarEventIdentifier != nil, let settings = calendarSettings {
                            Task {
                                await CalendarManager.shared.syncTrainEvent(
                                    train: train,
                                    stops: trainStops,
                                    seats: allSeats.filter { $0.trainID == train.id },
                                    titleFormat: settings.titleFormat,
                                    calendarIdentifier: settings.calendarIdentifier,
                                    travelTime: settings.travelTime
                                )
                            }
                        }

                        return trainChanged
                    }
                }
            }

            for await changed in group {
                if changed { didChange = true }
            }
        }

        if didChange {
            try? viewContext.save()
            refreshRowItems()
            syncJourneyState()
        }

        if isManual {
            manualRefreshCounter += 1
            reloadWidgetTimelines()
        }
    }
}

/// One row of the Today list.
private struct TodayRowEntry: Identifiable {
    /// What the row draws.
    let item: TrainRowItem
    /// What deleting the row takes with it: every train in a folded journey.
    let trains: [TrainRowItem]
    /// Set on a journey's lead row, folded or not, which carries the chevron.
    var journeyID: UUID? = nil
    var headerTrain: Train? = nil
    var extraCount: Int = 0
    var isExpanded: Bool = false

    var id: UUID { item.id }
}

#Preview {
    let container = AppStore.makeInMemoryContainer()
    // the three are one journey, so the list folds them into a single row
    let journeyID = UUID()

    // each call: the station, its platform and its time in minutes from now
    func add(_ number: String, _ calls: [(name: String, platform: String, minutes: Double)], delay: Int = 0) {
        let train = Train(
            id: UUID(), logo: "FR", number: number, identifier: number, provider: "trenitalia",
            last_update_time: Date(), delay: delay, direction: calls.last?.name ?? "", issue: "", journeyID: journeyID
        )
        container.viewContext.insert(train)
        for call in calls {
            let time = Date().addingTimeInterval(call.minutes * 60)
            container.viewContext.insert(Stop(
                id: train.id, name: call.name, platform: call.platform, weather: "", is_selected: true, status: 0,
                is_completed: call.minutes < 0, is_in_station: false, dep_delay: 0, arr_delay: 0,
                dep_time_id: time, arr_time_id: time, dep_time_eff: time, arr_time_eff: time, ref_time: time
            ))
        }
    }

    add("9612", [("Roma Termini", "10", -180), ("Milano Centrale", "3", -5)], delay: 5)
    // a tight connection, then a relaxed one
    add("9544", [("Milano Centrale", "5", 10), ("Torino Porta Nuova", "1", 60)])
    add("9248", [("Torino Porta Nuova", "3", 135), ("Paris Gare de Lyon", "A", 360)])

    return TodayView(
        ticketTrainID: .constant(nil),
        ticketSeatID: .constant(nil),
        showTicketView: .constant(false),
        searchText: .constant(""),
        navigationPath: .constant([])
    )
    .environment(\.managedObjectContext, container.viewContext)
}
