import SwiftUI
import CoreData
import StoreKit

extension String: @retroactive Identifiable {
    public var id: String { self }
}

/// A stop's name, tapped to open its own timetable — carried along with the moment
/// the stop itself is due, so that board reads as of the stop rather than of now.
struct StopBoardRequest: Identifiable {
    let name: String
    let referenceDate: Date
    var id: String { name }
}

struct DetailsView: View {
    // MARK: - Properties

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.requestReview) var requestReview
    @Environment(\.hasBezelStrip) private var hasBezelStrip
    @Environment(\.journeyMap) private var journeyMap
    @Environment(\.managedObjectContext) var viewContext
    @Stored var profiles: [UserProfile]

    let train: Train
    @Stored var stops: [Stop]
    @Stored var seats: [Seat]
    @Binding var showTicketInitially: Bool
    @Binding var ticketSeatID: UUID?
    /// Set by a tap on the Live Activity, and only there — see
    /// `TrainActivityLinks.liveActivitySource`. Triggers the one-second delayed
    /// scroll to the next station once the view appears.
    @Binding var scrollToNextStation: Bool

    /// True for a journey opened from a station board, which is not in the app at
    /// all: it is shown read-only, with nothing on it that only a saved train can
    /// answer for.
    let isPreview: Bool

    @State private var seatsSheet: Bool = false
    /// Set by the toolbar's seat button: with nothing in the list yet, the sheet
    /// goes straight on to asking for a seat.
    @State private var seatsSheetAddsSeat = false
    @State private var pendingSeatID: UUID?
    @State var showAllStops: Bool = false
    @State private var framing: MapFraming = .route
    /// The sheet over the map is open to the top, not just on the details.
    @State private var isSheetExpanded = false
    /// On the way back to the list: the sheet goes first, or it would stay over it.
    @State private var isLeaving = false
    @State private var hasAppeared = false
    @State private var detailsHeight: CGFloat = 200
    @State private var panelHeight: CGFloat = 0
    @State private var safeBottom: CGFloat = 0
    @State var routeDistanceKm: Int?
    @State var isRefreshing = false
    @State private var boardStation: StopBoardRequest?
    @State private var isBuying = false
    @State private var isInviting = false
    /// The ticket was paid, but its seat could not be read.
    @State private var showsBoughtAlert = false
    @State var summary = StopSummary.calculate(in: [])

    init(
        train: Train,
        showTicketInitially: Binding<Bool>,
        ticketSeatID: Binding<UUID?>,
        scrollToNextStation: Binding<Bool> = .constant(false),
        isPreview: Bool = false
    ) {
        self.train = train
        self.isPreview = isPreview
        let trainID = train.id
        _stops = Stored(where: .stops(of: trainID), sort: [NSSortDescriptor(key: "ref_time", ascending: true)])
        _seats = Stored(where: .seats(of: trainID))
        self._showTicketInitially = showTicketInitially
        self._ticketSeatID = ticketSeatID
        self._scrollToNextStation = scrollToNextStation
    }

    // MARK: - Computed

    /// A train of this person's: not one on a board, nor one they were invited to follow.
    private var isOwn: Bool { !isPreview && !train.isJoined }

    /// Nobody follows a train whose day is over.
    private var canInvite: Bool {
        !stops.isEmpty && summary.last.arr_time_eff >= Calendar.current.startOfDay(for: Date())
    }

    var baseStops: [Stop] {
        stops.filter(isShown)
    }

    /// True when the journey is today or already past.
    var showsLastUpdate: Bool {
        guard let departure = stops.map(\.ref_time).min() else { return false }
        return Calendar.current.startOfDay(for: departure) <= Calendar.current.startOfDay(for: Date())
    }

    /// From the day of the run on.
    var isRunDay: Bool {
        Date() >= firstStop.dep_time_id || Calendar.current.isDateInToday(firstStop.dep_time_id)
    }

    var firstStop: Stop { showAllStops ? stops.first ?? .placeholder() : summary.first }
    var lastStop: Stop { showAllStops ? stops.last ?? .placeholder() : summary.last }
    var firstStopNoIssues: Stop {
        showAllStops ? stops.first { $0.status != 3 } ?? firstStop : summary.firstNoIssues
    }
    var lastStopNoIssues: Stop {
        showAllStops ? stops.last { $0.status != 3 } ?? lastStop : summary.lastNoIssues
    }

    /// Where the journey begins, which is not always where the train does: a
    /// favourite saved from mid-route boards at one of the intermediate stops, and
    /// the rows key off these to decide whether a stop shows a departure time, an
    /// arrival time or both, and which of the two delays it reports.
    ///
    /// Showing the whole timetable changes the answer. Among every stop the train
    /// calls at, the one you board is an ordinary intermediate stop again — the
    /// train arrives there and leaves — so it goes back to showing both times.
    var firstIndex: Int { stops.firstIndex(where: isShown) ?? stops.startIndex }
    var lastIndex: Int { stops.lastIndex(where: isShown) ?? stops.indices.last ?? 0 }
    var firstIndexNoIssues: Int { stops.firstIndex { isShown($0) && $0.status != 3 } ?? firstIndex }
    var lastIndexNoIssues: Int { stops.lastIndex { isShown($0) && $0.status != 3 } ?? lastIndex }

    private func isShown(_ stop: Stop) -> Bool { showAllStops || stop.is_selected }

    // MARK: - Body

    var body: some View {
        screen
        .toolbar {
            if hasBezelStrip {
                stripActions
            } else {
                ToolbarSpacer(.flexible)

                if isOwn {
                    journeyActions
                }
            }
        }
        .background(appBackgroundColor)
        .background {
            LeavingObserver(onShown: { hasAppeared = true }) { leaving in
                // at once: sliding down, it would still be there when the list shows
                var transaction = Transaction()
                transaction.disablesAnimations = leaving
                withTransaction(transaction) { isLeaving = leaving }
            }
        }
        .onAppear {
            if !isPreview {
                ReviewManager.shared.requestReviewIfAppropriate(action: requestReview)
            }

            openAskedTicket()
        }
        .task(id: train.id) {
            advanceJourneyLocally()
            refreshDerivedState()
            guard !Task.isCancelled else { return }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            // A board opens a train by fetching its route, so on arrival here the
            // journey is already as new as the network can make it.
            guard !isPreview else { return }
            await updateTrainDetails()
            // The periodic sync on the Today list only ever reaches the two soonest
            // departures; opening a journey's own details is reason enough for its
            // Live Activity to exist regardless, so it is asked for here too.
            guard isOwn else { return }
            await TrainActivityManager.shared.startForOpenedDetails(train: train, stops: stops, seats: seats)
        }
        .task(id: train.id) {
            // The stop list keeps moving while the screen is open. Ask the API first
            // and let real data win; when the call comes back empty — no signal, or
            // nothing new — the clock carries the journey on from what is stored.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(isPreview ? 60 : 30))
                guard !Task.isCancelled else { break }
                await updateTrainDetails()
                guard !Task.isCancelled else { break }
                advanceJourneyLocally()
            }
        }
        .onChange(of: stops.count) { _, _ in
            refreshDerivedState()
        }
        .onChange(of: seatsSheet) { _, isShown in
            // the other ways in, a ticket link among them, never ask for a seat
            // and a ticket opens only the time it was asked for
            if !isShown {
                seatsSheetAddsSeat = false
                pendingSeatID = nil
            }
        }
        .onChange(of: showAllStops) { _, _ in
            summary = StopSummary.calculate(in: stops)
        }
        .onChange(of: showTicketInitially) { openAskedTicket() }
        .task(id: scrollToNextStation) {
            guard scrollToNextStation else { return }
            defer { scrollToNextStation = false }
            // A journey that has not left yet always opens on its first station;
            // only one already under way jumps ahead to what is next.
            guard Date() >= firstStop.dep_time_id else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            if let journeyMap { journeyMap.framing = .current } else { framing = .current }
        }
    }

    /// The details in a sheet over the map; on a wide window alone, with the map beside them.
    @ViewBuilder
    private var screen: some View {
        if let journeyMap {
            detailsPanel
                .navigationBarTitleDisplayMode(.inline)
                .onChange(of: mapContent, initial: true) { _, content in
                    if let content { journeyMap.content = content }
                }
                .onChange(of: journeyMap.request) { _, request in
                    guard !isPreview, let request else { return }
                    journeyMap.request = nil
                    answer(request)
                }
        } else {
            mapWithDetails
        }
    }

    private var mapWithDetails: some View {
        TrainMapView(
            stops: mapStops,
            coveredHeight: usesSheet ? sheetHeight + safeBottom : panelHeight + safeBottom,
            isCovered: usesSheet && isSheetExpanded,
            usesLocation: !isPreview,
            framing: $framing,
            isShown: hasAppeared,
            onSelect: { stop in
                if let stop = stops.first(where: { $0.name == stop.name }) { openBoard(of: stop) }
            },
            onBuy: canBuy ? { isBuying = true } : nil
        )
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { safeBottom = $0 }
        // the details sit in a sheet that stays over the map, or in a panel where a sheet
        // would cover the button under it
        .sheet(isPresented: .constant(usesSheet && !isLeaving)) {
            detailsPanel
                .presentationDetents([.height(sheetHeight), .large], selection: sheetDetent)
                .presentationBackgroundInteraction(.enabled(upThrough: .height(sheetHeight)))
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
        }
        .overlay(alignment: .bottomLeading) {
            if !usesSheet {
                detailsPanel
                    .frame(maxWidth: 480, maxHeight: 360)
                    .clipShape(.rect(cornerRadius: 32))
                    .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 32)) }
                    .padding(.horizontal, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            }
        }
    }

    // MARK: - Ticket

    /// Opens the ticket a link asked for.
    private func openAskedTicket() {
        guard showTicketInitially else { return }
        pendingSeatID = ticketSeatID
        seatsSheet = true
        showTicketInitially = false
        ticketSeatID = nil
    }

    /// A saved train that is still to leave, with no seat on it yet.
    private var canBuy: Bool {
        isOwn && seats.isEmpty && !stops.isEmpty && !train.isCancelled
            && ["trenitalia", "italo"].contains(train.provider)
            && summary.first.dep_time_id > Date()
    }

    /// Puts the travellers of a ticket bought on the website on the train.
    private func addBought(_ passengers: [EmailContentPassenger]) {
        guard !passengers.isEmpty else {
            showsBoughtAlert = true
            return
        }
        let added = EmailTrainService.addSeats(passengers, trainID: train.id, profile: profiles.primary, viewContext: viewContext)
        try? viewContext.save()
        HapticFeedback.success()
        reloadWidgetTimelines()
        Task { await TrainActivityManager.shared.startForOpenedDetails(train: train, stops: stops, seats: added) }
    }

    // MARK: - Map

    /// The feeds send live times from the day of the run on.
    var isLive: Bool {
        Date() >= firstStopNoIssues.dep_time_id || Calendar.current.isDateInToday(firstStopNoIssues.dep_time_id)
    }

    /// The stops the map knows the place of.
    private var mapStops: [MapStop] {
        let shown = baseStops
        return shown.compactMap { stop in
            guard let place = StationLookup.coordinates(for: stop.name) else { return nil }
            let style = statusStyle(of: stop)
            let arrival = TrainProgress.arrivalMoment(of: stop) ?? stop.ref_time
            return MapStop(
                id: stop.name,
                latitude: place.lat,
                longitude: place.lon,
                symbol: style.symbol,
                color: style.color,
                time: stop === shown.first || stop === firstStopNoIssues
                    ? clock(isLive ? stop.dep_time_eff : stop.dep_time_id, or: stop.dep_time_id)
                    : clock(isLive ? stop.arr_time_eff : stop.arr_time_id, or: stop.arr_time_id),
                platform: isLive && stop.platform.contains(where: \.isNumber) ? stop.platform : nil,
                isCompleted: stop.is_completed,
                isCancelled: isCancelled(stop),
                call: .init(arrival: arrival, departure: max(TrainProgress.departureMoment(of: stop) ?? arrival, arrival))
            )
        }
    }

    /// A time as the map shows it, or the booked one where there is no live one; the feeds
    /// also leave a time out, or send the start of 1970 for it.
    func clock(_ time: Date, or booked: Date) -> String? {
        [time, booked].first { $0.timeIntervalSince1970 > 0 }?.formatted(.dateTime.hour().minute())
    }

    /// When the train is due at a stop. The first stop has nothing to arrive from, so there
    /// it is the departure. A run that hasn't set out yet has no live times, only its timetable.
    private func stopTime(_ stop: Stop) -> Date {
        stops.firstIndex(where: { $0 === stop }) == firstIndex
            ? (isLive && stop.dep_time_eff != .distantPast ? stop.dep_time_eff : stop.dep_time_id)
            : (isLive && stop.arr_time_eff != .distantPast ? stop.arr_time_eff : stop.arr_time_id)
    }

    /// Opens a station's own board, as of the train's call there.
    func openBoard(of stop: Stop) {
        HapticFeedback.tap()
        boardStation = StopBoardRequest(name: stop.name, referenceDate: stopTime(stop))
    }

    // MARK: - Map beside the details

    /// What the map of a wide window shows of this journey: nothing of one on a board.
    private var mapContent: JourneyMap.Content? {
        isPreview ? nil : .init(trainID: train.id, stops: mapStops, canBuy: canBuy)
    }

    private func answer(_ request: JourneyMap.Request) {
        switch request {
        case .buy: isBuying = true
        case .board(let name):
            if let stop = stops.first(where: { $0.name == name }) { openBoard(of: stop) }
        }
    }

    // MARK: - Sheet

    /// A journey browsed off a board has a button of its own at the bottom.
    private var usesSheet: Bool { !isPreview && journeyMap == nil }

    /// Just the details, alerts included, down to where the stops begin. The sheet adds the
    /// home indicator's room by itself.
    private var sheetHeight: CGFloat { max(detailsHeight + 16 - safeBottom, 120) }

    private var sheetDetent: Binding<PresentationDetent> {
        Binding {
            isSheetExpanded ? .large : .height(sheetHeight)
        } set: { detent in
            isSheetExpanded = detent == .large
        }
    }

    /// Train, stations, delay and alerts, then the stops.
    private var detailsPanel: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                // in the panel the two would lie on each other without a stack of their own
                VStack {
                    details
                        .id("details")
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { detailsHeight = $0 }

                    stopsSection
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            // the sheet opens first, and only then does the list move
            .scrollDisabled(usesSheet && !isSheetExpanded)
            .onChange(of: isSheetExpanded) { _, isExpanded in
                guard !isExpanded else { return }
                withAnimation { proxy.scrollTo("details", anchor: .top) }
            }
            .sheet(item: $boardStation) { request in
                StationBoardView(initialStation: request.name, referenceDate: request.referenceDate)
            }
            .sheet(isPresented: $seatsSheet) {
                SeatsView(train: train, seats: seats, initialSeatID: pendingSeatID, addsSeatIfEmpty: seatsSheetAddsSeat)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $isInviting) {
                JourneyPeopleSheet(train: train, stops: stops)
            }
            .sheet(isPresented: $isBuying) {
                BuyTicketSheet(train: train, from: summary.first, to: summary.last, onBought: addBought)
            }
            .alert("Ticket bought", isPresented: $showsBoughtAlert) {
                Button("OK") {}
            } message: {
                Text("No seat on this train was found in it. With your email linked, it is added when the ticket arrives there; otherwise you can add it by hand.")
            }
        }
    }

    /// Everything that only makes sense once a journey is in the app: its seats
    /// and the people following it.
    @ToolbarContentBuilder
    private var journeyActions: some ToolbarContent {
        seatItem

        ToolbarSpacer(.fixed, placement: .topBarTrailing)

        inviteItem
    }

    /// On the Duo the system gathers the buttons in the strip down the right bezel, in
    /// the order they are declared, one spacer between each: people, seat.
    @ToolbarContentBuilder
    private var stripActions: some ToolbarContent {
        if isOwn {
            inviteItem

            ToolbarSpacer(.fixed, placement: .topBarTrailing)

            seatItem
        }
    }

    // add seat button
    @ToolbarContentBuilder
    private var seatItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                HapticFeedback.confirm()
                seatsSheetAddsSeat = true
                seatsSheet = true
            } label: {
                if hasBezelStrip {
                    // one plain symbol: a label of several views is left out of the strip's capsule
                    Image(systemName: "figure.seated.seatbelt")
                        .fontWeight(.semibold)
                } else {
                    HStack {
                        Image(systemName: "figure.seated.seatbelt")
                            .fontWeight(.semibold)

                        Text(seatTitle)
                    }
                    .fontDesign(appFontDesign)
                    .foregroundStyle(Color.primary)
                }
            }
        }
    }

    /// The first traveller's seat, or their name when it isn't known.
    private var seatTitle: String {
        guard let seat = seats.first else { return String(localized: "Add") }
        return seat.carriage.isEmpty || seat.number.isEmpty ? seat.name : "\(seat.carriage)-\(seat.number)"
    }

    @ToolbarContentBuilder
    private var inviteItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if canInvite {
                Button {
                    HapticFeedback.tap()
                    isInviting = true
                } label: {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.primary)
                }
                .accessibilityLabel("Invite people")
            }
        }
    }

}
