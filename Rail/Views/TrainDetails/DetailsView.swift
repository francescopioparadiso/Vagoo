import SwiftUI
import CoreData
import PhotosUI
import Vision
import CoreImage.CIFilterBuiltins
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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.managedObjectContext) private var viewContext
    @Stored private var profiles: [UserProfile]

    let train: Train
    @Stored private var stops: [Stop]
    @Stored private var seats: [Seat]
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
    @State private var showAllStops: Bool = false
    @State private var framing: MapFraming = .route
    /// The sheet over the map is open to the top, not just on the details.
    @State private var isSheetExpanded = false
    /// On the way back to the list: the sheet goes first, or it would stay over it.
    @State private var isLeaving = false
    @State private var isShown = false
    @State private var detailsHeight: CGFloat = 200
    @State private var panelHeight: CGFloat = 0
    @State private var safeBottom: CGFloat = 0
    @State private var routeDistanceKm: Int?
    @State private var isRefreshing = false
    @State private var boardStation: StopBoardRequest?
    @State private var isBuying = false
    @State private var isInviting = false
    /// The ticket was paid, but its seat could not be read.
    @State private var showsBoughtAlert = false
    @State private var stopSummary: StopSummary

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
        self._stopSummary = State(initialValue: StopSummary.calculate(in: []))
    }

    // MARK: - Computed

    private var summary: StopSummary { stopSummary }

    /// A train of this person's: not one on a board, nor one they were invited to follow.
    private var isOwn: Bool { !isPreview && !train.isJoined }

    /// Nobody follows a train whose day is over.
    private var canInvite: Bool {
        !stops.isEmpty && summary.last.arr_time_eff >= Calendar.current.startOfDay(for: Date())
    }

    private var baseStops: [Stop] {
        showAllStops ? stops : stops.filter { $0.is_selected }
    }

    /// True when the journey is today or already past.
    private var showsLastUpdate: Bool {
        let calendar = Calendar.current
        guard let departure = stops.sorted(by: { $0.ref_time < $1.ref_time }).first?.ref_time else { return false }
        return calendar.startOfDay(for: departure) <= calendar.startOfDay(for: Date())
    }

    private var firstStop: Stop {
        showAllStops ?
        stops.first ?? Stop.placeholder() :
        summary.first
    }
    private var lastStop: Stop {
        showAllStops ?
        stops.last ?? Stop.placeholder() :
        summary.last
    }
    private var firstStopNoIssues: Stop {
        showAllStops ?
        stops.first(where: { $0.status != 3 }) ?? stops.first ?? Stop.placeholder() :
        summary.firstNoIssues
    }
    private var lastStopNoIssues: Stop {
        showAllStops ?
        stops.last(where: { $0.status != 3 }) ?? stops.last ?? Stop.placeholder() :
        summary.lastNoIssues
    }

    /// Where the journey begins, which is not always where the train does: a
    /// favourite saved from mid-route boards at one of the intermediate stops, and
    /// the rows key off these to decide whether a stop shows a departure time, an
    /// arrival time or both, and which of the two delays it reports.
    ///
    /// Showing the whole timetable changes the answer. Among every stop the train
    /// calls at, the one you board is an ordinary intermediate stop again — the
    /// train arrives there and leaves — so it goes back to showing both times.
    private var firstIndex: Int {
        showAllStops
        ? stops.startIndex
        : stops.firstIndex(where: { $0.is_selected }) ?? stops.startIndex
    }
    private var lastIndex: Int {
        showAllStops
        ? (stops.indices.last ?? 0)
        : stops.lastIndex(where: { $0.is_selected }) ?? (stops.indices.last ?? 0)
    }
    private var firstIndexNoIssues: Int {
        showAllStops
        ? stops.firstIndex(where: { $0.status != 3 }) ?? firstIndex
        : stops.firstIndex(where: { $0.is_selected && $0.status != 3 }) ?? firstIndex
    }
    private var lastIndexNoIssues: Int {
        showAllStops
        ? stops.lastIndex(where: { $0.status != 3 }) ?? lastIndex
        : stops.lastIndex(where: { $0.is_selected && $0.status != 3 }) ?? lastIndex
    }

    // MARK: - Body

    var body: some View {
        TrainMapView(
            stops: mapStops,
            coveredHeight: usesSheet ? sheetHeight + safeBottom : panelHeight + safeBottom,
            isCovered: usesSheet && isSheetExpanded,
            usesLocation: !isPreview,
            framing: $framing,
            isShown: isShown,
            onSelect: { stop in
                if let stop = stops.first(where: { $0.name == stop.name }) { openBoard(of: stop) }
            },
            onBuy: canBuy ? { isBuying = true } : nil
        )
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { safeBottom = $0 }
        // the details sit in a sheet that stays over the map, or in a panel where a sheet
        // would cover what is beside the map or the button under it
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
            LeavingObserver(onShown: { isShown = true }) { leaving in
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
            stopSummary = StopSummary.calculate(in: stops)
            routeDistanceKm = distanceBetweenStations(from: summary.first.name, to: summary.last.name)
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
            stopSummary = StopSummary.calculate(in: stops)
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
            framing = .current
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
        isOwn && seats.isEmpty && !stops.isEmpty && train.issue != "Treno cancellato"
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
    private var isLive: Bool {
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
    private func clock(_ time: Date, or booked: Date) -> String? {
        [time, booked].first { $0.timeIntervalSince1970 > 0 }?.formatted(.dateTime.hour().minute())
    }

    /// When the train is due at a stop. The first stop has nothing to arrive from, so there
    /// it is the departure. A run that hasn't set out yet has no live times, only its timetable.
    private func stopTime(_ stop: Stop) -> Date {
        return stops.firstIndex(where: { $0 === stop }) == firstIndex
            ? (isLive && stop.dep_time_eff != .distantPast ? stop.dep_time_eff : stop.dep_time_id)
            : (isLive && stop.arr_time_eff != .distantPast ? stop.arr_time_eff : stop.arr_time_id)
    }

    /// Opens a station's own board, as of the train's call there.
    private func openBoard(of stop: Stop) {
        HapticFeedback.tap()
        boardStation = StopBoardRequest(name: stop.name, referenceDate: stopTime(stop))
    }

    // MARK: - Sheet

    /// Beside the list of trains, on a wide screen, a sheet would cover the list; and a
    /// journey browsed off a board has a button of its own at the bottom.
    private var usesSheet: Bool { !isPreview && horizontalSizeClass != .regular }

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

    private var details: some View {
        VStack {
            // train logo and number
            HStack(spacing: 4) {
                Image(train.logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: UIFont.preferredFont(forTextStyle: .title3).lineHeight * 0.8)
                
                Text(train.number)
                    .font(.title3)
                    .fontDesign(appFontDesign)
                    .fontWeight(.semibold)
                    .fontDesign(appFontDesign)
                    .foregroundStyle(Color.primary)
                
                Spacer()
            }
            .padding(.horizontal).padding(.top, 28)
            
            // departure and arrival
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(firstStopNoIssues.name)
                        .font(.subheadline)
                        .fontDesign(appFontDesign)
                        .foregroundStyle(train.issue == "Treno cancellato" ? Color.red : Color.primary)
                        .strikethrough(train.issue == "Treno cancellato")
                    
                    Spacer()
                    
                    if train.issue == "Treno cancellato" {
                        Text(firstStopNoIssues.dep_time_id.formatted(.dateTime.hour().minute()))
                            .font(.subheadline)
                            .fontDesign(appFontDesign)
                            .strikethrough()
                            .foregroundStyle(Color.red)
                            .monospacedDigit()
                    } else if Date() >= firstStop.dep_time_id || Calendar.current.isDateInToday(firstStop.dep_time_id) {
                        HStack {
                            if firstStopNoIssues.dep_delay != 0 {
                                Text(firstStopNoIssues.dep_time_id.formatted(.dateTime.hour().minute()))
                                    .font(.subheadline)
                                    .fontDesign(appFontDesign)
                                    .strikethrough()
                                    .foregroundStyle(Color.secondary)
                                    .monospacedDigit()
                            }
                            
                            Text(firstStopNoIssues.dep_time_eff.formatted(.dateTime.hour().minute()))
                                .font(.subheadline)
                                .fontDesign(appFontDesign)
                                .foregroundStyle(firstStopNoIssues.dep_delay > 0 ? Color.red : Color.green)
                                .monospacedDigit()
                        }
                    } else {
                        Text(firstStopNoIssues.dep_time_id.formatted(.dateTime.hour().minute()))
                            .font(.subheadline)
                            .fontDesign(appFontDesign)
                            .foregroundStyle(Date() >= firstStopNoIssues.dep_time_id && firstStopNoIssues.dep_delay == 0 ? Color.green : Color.primary)
                            .monospacedDigit()
                    }
                }
                
                HStack {
                    Text(lastStopNoIssues.name)
                        .font(.subheadline)
                        .fontDesign(appFontDesign)
                        .foregroundStyle(train.issue == "Treno cancellato" ? Color.red : Color.primary)
                        .strikethrough(train.issue == "Treno cancellato")
                    
                    Spacer()
                    
                    if train.issue == "Treno cancellato" {
                        Text(lastStopNoIssues.arr_time_id.formatted(.dateTime.hour().minute()))
                            .font(.subheadline)
                            .fontDesign(appFontDesign)
                            .strikethrough()
                            .foregroundStyle(Color.red)
                            .monospacedDigit()
                    } else if Date() >= firstStop.dep_time_id || Calendar.current.isDateInToday(firstStop.dep_time_id) {
                        HStack {
                            if lastStopNoIssues.arr_delay != 0 {
                                Text(lastStopNoIssues.arr_time_id.formatted(.dateTime.hour().minute()))
                                    .font(.subheadline)
                                    .fontDesign(appFontDesign)
                                    .strikethrough()
                                    .foregroundStyle(Color.secondary)
                                    .monospacedDigit()
                            }
                            
                            Text(lastStopNoIssues.arr_time_eff.formatted(.dateTime.hour().minute()))
                                .font(.subheadline)
                                .fontDesign(appFontDesign)
                                .foregroundStyle(lastStopNoIssues.arr_delay > 0 ? Color.red : Color.green)
                                .monospacedDigit()
                        }
                    } else if Date() >= firstStop.dep_time_id && lastStop.arr_delay == 0 {
                        Text(lastStopNoIssues.arr_time_id.formatted(.dateTime.hour().minute()))
                            .font(.subheadline)
                            .fontDesign(appFontDesign)
                            .foregroundStyle(Color.green)
                            .monospacedDigit()
                    } else {
                        Text(lastStopNoIssues.arr_time_id.formatted(.dateTime.hour().minute()))
                            .font(.subheadline)
                            .fontDesign(appFontDesign)
                            .foregroundStyle(Color.primary)
                            .monospacedDigit()
                    }
                }
            }
            .padding(.horizontal).padding(.top, 8)
            
            // delay bar
            if train.issue == "Treno cancellato" {
                ZStack {
                    Text(train.issue)
                        .font(.subheadline)
                        .fontDesign(appFontDesign)
                        .foregroundStyle(Color.red)
                        .padding(.vertical, 8)
                }
                .frame(maxWidth: .infinity)
                .background(Color.red.opacity(0.15))
                .cornerRadius(16)
                .padding(8)
            } else if Date() < firstStop.dep_time_id {
                ZStack {
                    let depTime = {
                        if firstStop.dep_time_eff != .distantPast && Calendar.current.isDateInToday(firstStop.dep_time_eff) {
                            return firstStop.dep_time_eff
                        } else {
                            return firstStop.dep_time_id
                        }
                    }()
                    
                    let timeToDeparture = Calendar.current.dateComponents([.day, .hour, .minute], from: Date(), to: depTime)
                    let day = timeToDeparture.day ?? 0
                    let hour = timeToDeparture.hour ?? 0
                    let minute = timeToDeparture.minute ?? 0
                    
                    let timeString: LocalizedStringKey = {
                        if day > 0 {
                            return "Departure on \(depTime.formatted(date: .abbreviated, time: .omitted))"
                        } else if hour > 0 && minute > 0 {
                            return "Departure in \(hour)h \(minute)m"
                        } else if hour > 0 && minute == 0 {
                            return "Departure in \(hour)h"
                        } else if minute > 0 {
                            return "Departure in \(minute)m"
                        } else {
                            return "About to depart"
                        }
                    }()
                    
                    Text(timeString)
                        .font(.subheadline)
                        .fontDesign(appFontDesign)
                        .padding(.vertical, 8).padding(.horizontal)
                }
                .frame(maxWidth: .infinity)
                .background(Color.gray.opacity(0.15))
                .cornerRadius(16)
                .padding(.vertical, 8).padding(.horizontal, 16)
            } else if Date() > lastStop.arr_time_eff {
                HStack (spacing: 8) {
                    ZStack {
                        Text("Arrived on \(lastStopNoIssues.arr_time_eff.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline)
                            .fontDesign(appFontDesign)
                            .padding(.vertical, 8).padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color.gray.opacity(0.15))
                    .cornerRadius(16)
                    .padding(.leading)
                    .padding(.vertical, 8)
                    .padding(.trailing, train.issue != "Treno cancellato" ? CGFloat(0) : CGFloat(16))
                    
                    if train.issue != "Treno cancellato" {
                        ZStack {
                            let delayString: Text = {
                                if lastStopNoIssues.arr_delay < 0 {
                                    let delay = abs(lastStopNoIssues.arr_delay)
                                    if delay >= 60 {
                                        return Text(verbatim: "\(delay / 60)h \(delay % 60)m")
                                    }
                                    return Text(verbatim: "\(delay)m")
                                } else if lastStopNoIssues.arr_delay == 0 {
                                    return Text("On time")
                                } else {
                                    if lastStopNoIssues.arr_delay >= 60 {
                                        let delay = lastStopNoIssues.arr_delay
                                        return Text(verbatim: "\(delay / 60)h \(delay % 60)m")
                                    }
                                    return Text(verbatim: "\(lastStopNoIssues.arr_delay)m")
                                }
                            }()
                            
                            delayString
                                .font(.subheadline)
                                .fontDesign(appFontDesign)
                                .foregroundStyle(lastStopNoIssues.arr_delay > 0 ? .red : .green)
                                .padding(.vertical, 8).padding(.horizontal)
                        }
                        .background(lastStopNoIssues.arr_delay > 0 ? Color.red.opacity(0.15) : Color.green.opacity(0.15))
                        .cornerRadius(16)
                        .padding(.trailing).padding(.vertical, 8)
                    }
                }
            } else {
                ZStack {
                    let delayString: LocalizedStringKey = {
                        if train.delay < 0 {
                            let delay = abs(train.delay)
                            if delay >= 60 {
                                return "Early of \(delay / 60)h \(delay % 60)m"
                            }
                            return "Early of \(delay)m"
                        } else if train.delay == 0 {
                            return "On time"
                        } else {
                            if train.delay >= 60 {
                                return "Late of \(train.delay / 60)h \(train.delay % 60)m"
                            }
                            return "Late of \(train.delay)m"
                        }
                    }()
                    
                    Text(delayString)
                        .font(.subheadline)
                        .fontDesign(appFontDesign)
                        .foregroundStyle(train.delay > 0 ? .red : .green)
                        .padding(.vertical, 8)
                }
                .frame(maxWidth: .infinity)
                .background(train.delay > 0 ? Color.red.opacity(0.15) : Color.green.opacity(0.15))
                .cornerRadius(16)
                .padding(.vertical, 8).padding(.horizontal, 16)
            }
            
            // other info
            HStack(spacing: 16) {
                if !train.direction.isEmpty && train.direction != "--" {
                    HStack(spacing: 2) {
                        Image(systemName: "train.side.front.car")
                        Text(train.direction)
                    }
                    .font(.caption)
                    .fontDesign(appFontDesign)
                    .foregroundStyle(Color.secondary)
                }
                
                if let routeDistanceKm, routeDistanceKm != 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "point.bottomleft.forward.to.point.topright.scurvepath.fill")
                        Text("\(routeDistanceKm) km")
                    }
                    .font(.caption)
                    .fontDesign(appFontDesign)
                    .foregroundStyle(Color.secondary)
                }
                
                HStack(spacing: 2) {
                    Image(systemName: "clock.fill")
                    
                    let depTime = {
                        if Date() < firstStopNoIssues.dep_time_id {
                            return firstStopNoIssues.dep_time_id
                        } else {
                            return firstStopNoIssues.dep_time_eff
                        }
                    }()
                    
                    let arrTime = {
                        if Date() < firstStopNoIssues.dep_time_id {
                            return lastStopNoIssues.arr_time_id
                        } else {
                            return lastStopNoIssues.arr_time_eff
                        }
                    }()
                    
                    let minutes = Calendar.current.dateComponents([.minute], from: depTime, to: arrTime).minute ?? 0
                    let hours = Calendar.current.dateComponents([.hour], from: depTime, to: arrTime).hour ?? 0
                    
                    let timeString = {
                        if hours > 0 && minutes % 60 != 0 {
                            return "\(hours)h \(minutes % 60)m"
                        } else if hours > 0 && minutes % 60 == 0 {
                            return "\(hours)h"
                        } else {
                            return "\(minutes)m"
                        }
                    }()
                    
                    Text(timeString)
                        .fontDesign(appFontDesign)
                }
                .font(.caption)
                .foregroundStyle(Color.secondary)
            }
            
            // train issue
            if !train.issue.isEmpty && train.issue != "Treno cancellato" {
                HStack {
                    Image(systemName: "exclamationmark.bubble.fill")
                        .font(.title)

                    Text(train.issue)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 0)
                }
                .fontDesign(appFontDesign)
                .foregroundStyle(Color.red)
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.red.opacity(0.15))
                .cornerRadius(24)
                .padding()
                .padding(.top, 24)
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

                    let textString = {
                        if let firstUser = seats.first {
                            let carriage = firstUser.carriage
                            let number = firstUser.number
                            if !carriage.isEmpty && !number.isEmpty {
                                return "\(carriage)-\(number)"
                            } else {
                                return "\(firstUser.name)"
                            }
                        }
                        return String(localized: "Add")
                    }()

                    Text(textString)
                }
                .fontDesign(appFontDesign)
                .foregroundStyle(Color.primary)
                }
            }
        }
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

    /// The trailing chip on a stop row: how late the train was, that it is standing
    /// there now, or how long until it arrives.
    ///
    /// `isBoardingStop` is the journey's own first stop rather than the train's, so a
    /// favourite joined mid-route reports its departure delay instead of an arrival
    /// it never had.
    @ViewBuilder
    private func stopStatusChip(for stop: Stop, isBoardingStop: Bool) -> some View {
        if stop.is_completed && (!stop.is_in_station || Date() >= stop.arr_time_eff) {
            let delay = isBoardingStop ? stop.dep_delay : stop.arr_delay
            chip(text: durationLabel(minutes: delay),
                 color: delay > 0 ? .red : .green)
        } else if stop.is_completed {
            chip(text: String(localized: "At the station"), color: .blue)
        } else {
            let time = isBoardingStop ? stop.dep_time_eff : stop.arr_time_eff
            let parts = Calendar.current.dateComponents([.hour, .minute], from: Date(), to: time)
            let hours = abs(parts.hour ?? 0)
            let minutes = abs(parts.minute ?? 0)
            let label = hours == 0 && minutes == 0
                ? String(localized: "At the station")
                : (hours > 0 ? "\(hours)h \(minutes % 60)m" : "\(minutes)m")
            chip(text: label, color: .blue)
        }
    }

    private func chip(text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote)
            .fontDesign(appFontDesign)
            .foregroundStyle(color)
            .padding(.vertical, 8)
            .padding(.horizontal)
            .background(color.opacity(0.2))
            .cornerRadius(16)
    }

    /// "5m", "1h", "1h 20m" — used for the delay carried by a stop.
    private func durationLabel(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes)m" }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
    }

    private func isCancelled(_ stop: Stop) -> Bool {
        stop.status == 3 || train.issue == "Treno cancellato"
    }

    /// A stop's name in the list: red as soon as it is cancelled, orange if it
    /// was not scheduled, once the train has left.
    private func textColor(of stop: Stop) -> Color {
        if isCancelled(stop) { return .red }
        return stop.status == 2 && Date() >= firstStopNoIssues.dep_time_id ? .orange : .primary
    }

    /// A stop's symbol and colour: scheduled, not scheduled, cancelled, and whether the
    /// train has been there.
    private func statusStyle(of stop: Stop) -> (symbol: String, color: Color) {
        if isCancelled(stop) { return ("xmark.circle.fill", .red) }
        if Date() < firstStopNoIssues.dep_time_id { return ("circle.dashed", .blue) }
        // 0 and 1 are regular, 2 was not scheduled
        guard (0...2).contains(stop.status) else { return ("questionmark.circle.fill", .gray) }
        let isDone = stop.is_completed && firstStop.dep_time_id < Date()
        return (isDone ? "checkmark.circle.fill" : "circle.dashed", stop.status == 2 ? .orange : .blue)
    }

    // MARK: - Subviews

    /// The route: every stop with its times, delay chip and platform.
    @ViewBuilder
    private var stopsSection: some View {
        let displayedStops = baseStops
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(displayedStops.count) stops")
                    .font(.footnote)
                    .fontDesign(appFontDesign)
                    .foregroundStyle(.secondary)
            
                Spacer()
            
                if (stops.filter{ $0.is_selected }).count != stops.count {
                    Text("Show all stops")
                        .font(.footnote)
                        .fontDesign(appFontDesign)
                        .foregroundStyle(Color.secondary)
                
                    Toggle("", isOn: $showAllStops)
                        .labelsHidden()
                        .tint(Color.accentColor)
                }
            }
        
            Divider()
        
            LazyVStack {
                ForEach(displayedStops.indices, id: \.self) { index in
                    let stop = displayedStops[index]
                    let routeIndex = stops.firstIndex { $0 === stop } ?? index
                
                    HStack(spacing: 8) {
                        /// stop status
                        let stopStatusEmoji = statusStyle(of: stop)
                    
                        Image(systemName: stopStatusEmoji.0)
                            .font(isLive ? .system(size: 40) : .largeTitle)
                            .foregroundStyle(stopStatusEmoji.1)
                    
                        /// stop info
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                // the name opens that station's own board, so a
                                // stop on the way is one tap from what else calls there
                                HStack(spacing: 3) {
                                    Text(stop.name)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .minimumScaleFactor(0.5)

                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .font(.caption).fontWeight(.semibold)
                                .fontDesign(appFontDesign)
                                .strikethrough(isCancelled(stop))
                                .foregroundStyle(textColor(of: stop))
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    openBoard(of: stop)
                                }
                            
                                if isCancelled(stop) {
                                    HStack(spacing: 2) {
                                        Image(systemName: routeIndex == firstIndex ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                                        Text(routeIndex == firstIndex ? stop.dep_time_id.formatted(.dateTime.hour().minute()) : stop.arr_time_id.formatted(.dateTime.hour().minute()))
                                            .monospacedDigit()
                                    }
                                    .font(.caption2)
                                    .fontDesign(appFontDesign)
                                    .foregroundStyle(Color.red)
                                    .strikethrough()
                                } else {
                                    HStack(spacing: 8) {
                                        if routeIndex != firstIndex && routeIndex != firstIndexNoIssues {
                                            HStack(spacing: 2) {
                                                Image(systemName: "arrow.down.right.circle.fill")
                                                Text(isLive ? stop.arr_time_eff.formatted(.dateTime.hour().minute()) : stop.arr_time_id.formatted(.dateTime.hour().minute()))
                                                    .monospacedDigit()
                                            }
                                        }
                                    
                                        if routeIndex != lastIndex && routeIndex != lastIndexNoIssues {
                                            HStack(spacing: 2) {
                                                Image(systemName: "arrow.up.right.circle.fill")
                                                Text(isLive ? stop.dep_time_eff.formatted(.dateTime.hour().minute()) : stop.dep_time_id.formatted(.dateTime.hour().minute()))
                                                    .monospacedDigit()
                                            }
                                        }
                                    }
                                    .font(.caption2)
                                    .fontDesign(appFontDesign)
                                    .foregroundStyle(Date() < (firstStopNoIssues.dep_time_id) ? Color.primary : stop.status == 2 ? Color.orange : Color.primary)
                                }
                            }
                        
                            Spacer()
                        
                            if stop.status != 3 && train.issue != "Treno cancellato" {
                                if Date() > firstStop.dep_time_id || Calendar.current.isDate(firstStop.dep_time_id, inSameDayAs: Date()) {
                                    stopStatusChip(for: stop, isBoardingStop: routeIndex == firstIndex)
                                }
                            
                                // MARK: - Platform
                                if Date() > firstStop.dep_time_id || Calendar.current.isDate(firstStop.dep_time_id, inSameDayAs: Date()) {
                                    HStack(spacing: 4) {
                                        Image(systemName: routeIndex == firstIndex ? "arrow.up.right" : "arrow.down.right")
                                            .padding(.vertical, 8).padding(.leading)
                                        Text(stop.platform)
                                            .padding(.vertical, 8).padding(.trailing)
                                    }
                                    .frame(minWidth: 64)
                                    .font(.footnote)
                                    .fontDesign(appFontDesign)
                                    .fontWeight(.medium)
                                    .background(Color.yellow.opacity(0.5))
                                    .cornerRadius(16)
                                
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 4).padding(.vertical, 8)
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .scrollIndicators(.hidden)
            .listStyle(.plain)
        
            // status legend
            HStack (spacing: 8) {
                HStack (spacing: 2) {
                    Image(systemName: "circle.fill")
                    Text("Scheduled")
                }
                .foregroundStyle(Color.blue)
            
                HStack (spacing: 2) {
                    Image(systemName: "circle.fill")
                    Text("Not scheduled")
                }
                .foregroundStyle(Color.orange)
            
                HStack (spacing: 2) {
                    Image(systemName: "circle.fill")
                    Text("Cancelled")
                }
                .foregroundStyle(Color.red)
            }
            .font(.system(size: 10))
            .fontDesign(appFontDesign)
            .fontWeight(.medium)
            .frame(maxWidth: .infinity)
            .padding(.top, 32)
        
            // a future journey has nothing live to report yet
            if showsLastUpdate {
                Text("Last update: \(train.last_update_time.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10))
                    .fontDesign(appFontDesign)
                    .foregroundStyle(Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(8)
            }
        }
        .padding()
    }

    // MARK: - Actions

    /// Applies whatever the clock alone implies about the journey's progress.
    @MainActor
    private func advanceJourneyLocally() {
        guard TrainProgress.advance(train: train, stops: stops) else { return }
        persist()
        refreshDerivedState()
    }

    /// A journey being looked at off a board is never written down: its context is
    /// never saved, so browsing a timetable costs no disk writes and no iCloud
    /// traffic at all.
    @MainActor
    private func persist() {
        guard !isPreview else { return }
        try? viewContext.save()
    }

    @MainActor
    private func refreshDerivedState() {
        stopSummary = StopSummary.calculate(in: stops)
        routeDistanceKm = distanceBetweenStations(from: summary.first.name, to: summary.last.name)
    }

    @MainActor
    private func updateTrainDetails() async {
        guard !isRefreshing, !ScreenshotMode.isActive else { return }

        // Only a run that can still be today's is asked about; an older one keeps what
        // it was last told, completed by the clock in `TrainProgress.advance`.
        guard TrainProgress.canFetch(stops: stops) else { return }

        if Date().timeIntervalSince(train.last_update_time) < 25 {
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        let todayStops = stops

        /// fetch new data
        let results: [String:Any] = await {
            switch train.provider {
                case "trenitalia":
                    return await TrenitaliaAPI().info(identifier: train.identifier) ?? [:]
                case "italo":
                    return await ItaloAPI().info(identifier: train.identifier) ?? [:]
                default:
                    return [:]
            }
        }()
        guard !results.isEmpty else { return }

        /// update train data, only writing values that actually changed so
        /// unchanged refreshes don't dirty the context and re-render observers
        var trainChanged = false
        let newDelay = results["delay"] as? Int ?? 0
        let newDirection = results["direction"] as? String ?? ""
        let newIssue = results["issue"] as? String ?? ""
        if train.delay != newDelay { train.delay = newDelay; trainChanged = true }
        if train.direction != newDirection { train.direction = newDirection; trainChanged = true }
        if train.issue != newIssue { train.issue = newIssue; trainChanged = true }

        /// update stops data
        var stopsChanged = false
        let stopsUpdated = results["stops"] as? [[String:Any]] ?? []
        for stop in todayStops {
            /// get the stop updated whose name correspond to the today stops
            guard let stopUpdated = stopsUpdated.first(where: { ($0["name"] as? String) == stop.name }) else { continue }

            let newPlatform = stopUpdated["platform"] as? String ?? ""
            let newStatus = stopUpdated["status"] as? Int ?? 0
            let newCompleted = stopUpdated["is_completed"] as? Bool ?? false
            let newInStation = stopUpdated["is_in_station"] as? Bool ?? false
            let newDepDelay = stopUpdated["dep_delay"] as? Int ?? 0
            let newArrDelay = stopUpdated["arr_delay"] as? Int ?? 0
            let newDepEff = stopUpdated["dep_time_eff"] as? Date ?? .distantPast
            let newArrEff = stopUpdated["arr_time_eff"] as? Date ?? .distantPast

            if stop.platform != newPlatform { stop.platform = newPlatform; stopsChanged = true }
            if stop.status != newStatus { stop.status = newStatus; stopsChanged = true }
            if stop.is_completed != newCompleted { stop.is_completed = newCompleted; stopsChanged = true }
            if stop.is_in_station != newInStation { stop.is_in_station = newInStation; stopsChanged = true }
            if stop.dep_delay != newDepDelay { stop.dep_delay = newDepDelay; stopsChanged = true }
            if stop.arr_delay != newArrDelay { stop.arr_delay = newArrDelay; stopsChanged = true }
            if stop.dep_time_eff != newDepEff { stop.dep_time_eff = newDepEff; stopsChanged = true }
            if stop.arr_time_eff != newArrEff { stop.arr_time_eff = newArrEff; stopsChanged = true }
        }

        guard trainChanged || stopsChanged else { return }

        train.last_update_time = results["last_update_time"] as? Date ?? .distantPast

        stopSummary = StopSummary.calculate(in: stops)

        // update calendar event if exists
        if train.calendarEventIdentifier != nil,
           let settings = profiles.primary?.calendarSettings {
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

private func detailsPreview(train: Train, stops: [Stop], seats: [Seat] = []) -> some View {
    let container: NSPersistentContainer = {
        return AppStore.makeInMemoryContainer()
    }()
    let context = container.viewContext
    context.insert(train)
    stops.forEach { context.insert($0) }
    seats.forEach { context.insert($0) }
    try? context.save()

    return NavigationStack {
        DetailsView(train: train, showTicketInitially: .constant(false), ticketSeatID: .constant(nil))
            .environment(\.managedObjectContext, container.viewContext)
    }
}

#Preview {
    let trainId = UUID()
    let now = Date()
    
    let mockTrain = Train(
        id: trainId,
        logo: "FR",
        number: "9612",
        identifier: "TS/9612/123456",
        provider: "trenitalia",
        last_update_time: now,
        delay: 50,
        direction: "Salerno",
        issue: ""
    )
    
    let mockStops = [
        Stop(id: trainId, name: "Torino Porta Nuova", platform: "3", weather: "☀️ 2°C", is_selected: true, status: 0, is_completed: true, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now, arr_time_id: now, dep_time_eff: now, arr_time_eff: now, ref_time: now),
        Stop(id: trainId, name: "Torino Porta Susa", platform: "1", weather: "☀️ 2°C", is_selected: true, status: 0, is_completed: true, is_in_station: false, dep_delay: 2, arr_delay: 1, dep_time_id: now.addingTimeInterval(600), arr_time_id: now.addingTimeInterval(600), dep_time_eff: now.addingTimeInterval(720), arr_time_eff: now.addingTimeInterval(660), ref_time: now.addingTimeInterval(600)),
        Stop(id: trainId, name: "Vercelli", platform: "2", weather: "🌫️ 0°C", is_selected: false, status: 0, is_completed: true, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(1800), arr_time_id: now.addingTimeInterval(1800), dep_time_eff: now.addingTimeInterval(1800), arr_time_eff: now.addingTimeInterval(1800), ref_time: now.addingTimeInterval(1800)),
        Stop(id: trainId, name: "Novara", platform: "3", weather: "🌫️ 0°C", is_selected: false, status: 0, is_completed: true, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(2400), arr_time_id: now.addingTimeInterval(2400), dep_time_eff: now.addingTimeInterval(2400), arr_time_eff: now.addingTimeInterval(2400), ref_time: now.addingTimeInterval(2400)),
        Stop(id: trainId, name: "Milano Centrale", platform: "14", weather: "⛅️ 1°C", is_selected: true, status: 0, is_completed: false, is_in_station: true, dep_delay: 5, arr_delay: 4, dep_time_id: now.addingTimeInterval(3600), arr_time_id: now.addingTimeInterval(3600), dep_time_eff: now.addingTimeInterval(3900), arr_time_eff: now.addingTimeInterval(3840), ref_time: now.addingTimeInterval(3600)),
        Stop(id: trainId, name: "Milano Rogoredo", platform: "6", weather: "⛅️ 1°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(4500), arr_time_id: now.addingTimeInterval(4500), dep_time_eff: now.addingTimeInterval(4500), arr_time_eff: now.addingTimeInterval(4500), ref_time: now.addingTimeInterval(4500)),
        Stop(id: trainId, name: "Reggio Emilia AV", platform: "1", weather: "☁️ 3°C", is_selected: false, status: 3, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(6600), arr_time_id: now.addingTimeInterval(6600), dep_time_eff: now.addingTimeInterval(6600), arr_time_eff: now.addingTimeInterval(6600), ref_time: now.addingTimeInterval(6600)),
        Stop(id: trainId, name: "Bologna Centrale", platform: "17", weather: "🌧️ 4°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(8400), arr_time_id: now.addingTimeInterval(8400), dep_time_eff: now.addingTimeInterval(8400), arr_time_eff: now.addingTimeInterval(8400), ref_time: now.addingTimeInterval(8400)),
        Stop(id: trainId, name: "Firenze S.M.N.", platform: "9", weather: "🌧️ 6°C", is_selected: true, status: 2, is_completed: false, is_in_station: false, dep_delay: 10, arr_delay: 8, dep_time_id: now.addingTimeInterval(12000), arr_time_id: now.addingTimeInterval(12000), dep_time_eff: now.addingTimeInterval(12600), arr_time_eff: now.addingTimeInterval(12480), ref_time: now.addingTimeInterval(12000)),
        Stop(id: trainId, name: "Roma Tiburtina", platform: "13", weather: "☁️ 9°C", is_selected: false, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(17400), arr_time_id: now.addingTimeInterval(17400), dep_time_eff: now.addingTimeInterval(17400), arr_time_eff: now.addingTimeInterval(17400), ref_time: now.addingTimeInterval(17400)),
        Stop(id: trainId, name: "Roma Termini", platform: "1", weather: "🌧️ 10°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(18000), arr_time_id: now.addingTimeInterval(18000), dep_time_eff: now.addingTimeInterval(18000), arr_time_eff: now.addingTimeInterval(18000), ref_time: now.addingTimeInterval(18000)),
        Stop(id: trainId, name: "Napoli Centrale", platform: "20", weather: "☀️ 12°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(21600), arr_time_id: now.addingTimeInterval(21600), dep_time_eff: now.addingTimeInterval(21600), arr_time_eff: now.addingTimeInterval(21600), ref_time: now.addingTimeInterval(21600))
    ]
    
    let mockSeats = [
        Seat(id: UUID(), trainID: trainId, name: "Marco", carriage: "5", number: "12A")
    ]

    detailsPreview(train: mockTrain, stops: mockStops, seats: mockSeats)
}

#Preview("Issue") {
    let trainId = UUID()
    let now = Date()
    
    let mockTrain = Train(
        id: trainId,
        logo: "FR",
        number: "9612",
        identifier: "TS/9612/123456",
        provider: "trenitalia",
        last_update_time: now,
        delay: 0,
        direction: "Salerno",
        issue: "Treno cancellato"
    )
    
    let mockStops = [
        Stop(id: trainId, name: "Torino Porta Nuova", platform: "3", weather: "☀️ 2°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now, arr_time_id: now, dep_time_eff: now, arr_time_eff: now, ref_time: now),
        Stop(id: trainId, name: "Milano Centrale", platform: "14", weather: "⛅️ 1°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(3600), arr_time_id: now.addingTimeInterval(3600), dep_time_eff: now.addingTimeInterval(3600), arr_time_eff: now.addingTimeInterval(3600), ref_time: now.addingTimeInterval(3600)),
        Stop(id: trainId, name: "Bologna Centrale", platform: "17", weather: "🌧️ 4°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(8400), arr_time_id: now.addingTimeInterval(8400), dep_time_eff: now.addingTimeInterval(8400), arr_time_eff: now.addingTimeInterval(8400), ref_time: now.addingTimeInterval(8400)),
        Stop(id: trainId, name: "Roma Termini", platform: "1", weather: "🌧️ 10°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(18000), arr_time_id: now.addingTimeInterval(18000), dep_time_eff: now.addingTimeInterval(18000), arr_time_eff: now.addingTimeInterval(18000), ref_time: now.addingTimeInterval(18000))
    ]

    detailsPreview(train: mockTrain, stops: mockStops)
}

#Preview("Generic Issue") {
    let trainId = UUID()
    let now = Date()
    
    let mockTrain = Train(
        id: trainId,
        logo: "FR",
        number: "9612",
        identifier: "TS/9612/123456",
        provider: "trenitalia",
        last_update_time: now,
        delay: 0,
        direction: "Salerno",
        issue: "Circolazione rallentata per guasto tecnico"
    )
    
    let mockStops = [
        Stop(id: trainId, name: "Torino Porta Nuova", platform: "3", weather: "☀️ 2°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now, arr_time_id: now, dep_time_eff: now, arr_time_eff: now, ref_time: now),
        Stop(id: trainId, name: "Milano Centrale", platform: "14", weather: "⛅️ 1°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(3600), arr_time_id: now.addingTimeInterval(3600), dep_time_eff: now.addingTimeInterval(3600), arr_time_eff: now.addingTimeInterval(3600), ref_time: now.addingTimeInterval(3600)),
        Stop(id: trainId, name: "Bologna Centrale", platform: "17", weather: "🌧️ 4°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(8400), arr_time_id: now.addingTimeInterval(8400), dep_time_eff: now.addingTimeInterval(8400), arr_time_eff: now.addingTimeInterval(8400), ref_time: now.addingTimeInterval(8400)),
        Stop(id: trainId, name: "Roma Termini", platform: "1", weather: "🌧️ 10°C", is_selected: true, status: 0, is_completed: false, is_in_station: false, dep_delay: 0, arr_delay: 0, dep_time_id: now.addingTimeInterval(18000), arr_time_id: now.addingTimeInterval(18000), dep_time_eff: now.addingTimeInterval(18000), arr_time_eff: now.addingTimeInterval(18000), ref_time: now.addingTimeInterval(18000))
    ]

    detailsPreview(train: mockTrain, stops: mockStops)
}
