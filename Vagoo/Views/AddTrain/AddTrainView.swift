import SwiftUI
import StoreKit

struct AddTrainView: View {
    // MARK: - Types

    enum FocusField: Hashable { case number, station(UUID) }

    // MARK: - Properties

    var focusInitially: Bool = false
    @Environment(\.requestReview) var requestReview
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) var displayScale
    @Environment(\.managedObjectContext) var viewContext
    @Stored var profiles: [UserProfile]

    @State var addTrainStep: AddTrainStep = .addTrain
    /// Which way the steps are sliding, like the Choose Train pages.
    @State private var stepMovesForward = true
    /// Set when a step change shows or leaves a searching or empty placeholder,
    /// which fades rather than slides.
    @State private var stepFades = false
    /// A step change waiting for the update that sets its direction to land.
    @State private var stepRequest: StepRequest?
    @State private var stepRequestChanges: () -> Void = {}
    /// Whether the trains picked so far, pinned over a page, are broken out.
    @State var pickedSoFarExpanded = false
    @State var fetchState: FetchState = .idle

    @FocusState var focusedField: FocusField?

    @State var trainsFetched: [UUID: [String: Any]] = [:]
    @State var trainID_selected: UUID? = nil
    @State var stopsFetched: [[String: Any]] = []
    @State var stopsSelected: [[String: Any]] = []

    @State var searchType: SearchType = .stations
    @State var trainNumber: String = ""
    /// The outbound trip's stations in order, then the return's once added.
    @State var trips: [[StationEntry]] = [[StationEntry(), StationEntry()]]
    @State var returnDate: Date = Date()
    /// The station row being dragged by its handle to a new place.
    @State var stationDrag: StationDrag?
    @ScaledMetric var stationRowHeight: CGFloat = 52
    @State var stationSuggestions: [StationSuggestion] = []
    @State var stationFetchTask: Task<Void, Never>?
    /// The stations around the user, offered on an empty departure field.
    @State var nearbyStations: [StationSuggestion] = []
    @State var nearbyStationsTask: Task<Void, Never>?

    @State var recentSearches = RecentSearches.stations.load()
    @State var recentNumbers = RecentSearches.trainNumbers.load()

    @State var solutionsFetched: [Solution] = []
    @State var solutionID_selected: UUID? = nil
    @State var isSaving = false
    @State var prefetchTask: Task<Void, Never>?
    @State var prefetchedSegments: [UUID: [PreparedSolutionSegment]] = [:]
    /// Only one solution shows its legs at a time.
    @State var expandedSolutionID: UUID?
    @State var solutionSearchText = ""
    @State var solutionFilters = SolutionFilters()
    @State var solutionSort: SolutionSort?
    // searches with stops or a return: one page of trains for each leg
    @State var searchedLegs: [JourneyLeg] = []
    @State var legsFetched: [[Solution]] = []
    /// The train picked on each page so far. Going back leaves them in place,
    /// so the pages after keep their trains while they slide away.
    @State var legChoices: [Solution] = []
    @State var legPage = 0
    /// Search, filters, sort and open row of the pages not on screen.
    @State var pageStates: [Int: SolutionListState] = [:]
    /// Every train picked; what gets shown on its own and saved.
    @State var combinedSolution: Solution?
    /// The picked trains again, joined up day by day for the recap.
    @State var journeyDays: [Solution] = []
    /// Days open independently in the recap, unlike the one-at-a-time lists.
    @State var expandedDayIDs: Set<UUID> = []
    @State var dateSelected: Date = Date()
    @State private var showDatePickerPopover = false

    // MARK: - Computed

    private var dateSubtitle: Text {
        let cal = Calendar.current
        let dateString = dateSelected.formatted(.dateTime.day().month(.abbreviated))
        let timeString = dateSelected.formatted(.dateTime.hour().minute())

        if cal.isDateInYesterday(dateSelected) {
            return Text("Yesterday, \(dateString), \(timeString)")
        }
        if cal.isDateInToday(dateSelected) {
            return Text("Today, \(dateString), \(timeString)")
        }
        if cal.isDateInTomorrow(dateSelected) {
            return Text("Tomorrow, \(dateString), \(timeString)")
        }
        return Text(verbatim: "\(dateString), \(timeString)")
    }

    private var nextButtonIcon: String {
        switch addTrainStep {
        case .addTrain: trainID_selected == nil ? "chevron.right" : "checkmark"
        // stations: choosing a solution is the final step
        case .chooseTrain: searchType == .stations ? "checkmark" : "chevron.right"
        case .chooseStops: "chevron.right"
        case .chooseDate: "checkmark"
        }
    }

    var buttonIsActive: Bool {
        guard !isSaving else { return false }

        switch addTrainStep {
        case .addTrain:
            switch searchType {
            case .number:
                return trainNumber.count >= 2
            case .stations:
                // a station typed but never resolved can't be searched; an empty one is just ignored
                return trips.allSatisfy { stations in
                    stations.allSatisfy { $0.name.isEmpty || !$0.code.isEmpty }
                        && stations.filter { !$0.code.isEmpty }.count >= 2
                }
            }

        case .chooseTrain:
            guard searchType == .stations else { return trainID_selected != nil }
            // with stops or a return, only once every train is picked
            return isMultiLeg ? combinedSolution != nil : solutionID_selected != nil

        case .chooseStops:
            return stopsSelected.count >= 2

        case .chooseDate:
            return true
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack { stepContent }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if showsStationSuggestionBar,
                       let field = focusedField,
                       field != .number {
                        suggestionsPill(field: field)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.snappy, value: showsStationSuggestionBar)
                .navigationTitle(addTrainStep.title)
                .navigationBarTitleDisplayMode(.inline)
                // .container only: ignoring the keyboard region too would leave the
                // station suggestion bar stranded behind the keyboard
                .ignoresSafeArea(.container, edges: .bottom)
                .background(appBackgroundColor.ignoresSafeArea())
                .toolbar(.hidden, for: .tabBar)
                .toolbar { toolbarItems }
        }
        .onAppear {
            // the keyboard would cover the recent searches
            if focusInitially, recentSearches.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    focusedField = searchType == .number ? .number : firstStationField
                }
            }
        }
        .onDisappear {
            stationFetchTask?.cancel()
            nearbyStationsTask?.cancel()
            nearbyStationsTask = nil
            resetFormState()
        }
        .onChange(of: fetchState) { oldValue, newValue in
            // timer to prevent infinite fetching state
            if oldValue == .idle && newValue == .fetching {
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                    if fetchState == .fetching { fetchState = .failure }
                }
            }
        }
        .onChange(of: searchType) { _, newValue in
            stationFetchTask?.cancel()
            stationSuggestions = []
            focusedField = newValue == .number ? .number : firstStationField
        }
        .onChange(of: focusedField) { oldValue, newValue in
            // tapping straight into the next field still counts as choosing the
            // station the user typed, so the journey stays resolvable
            if let oldValue, oldValue != .number, oldValue != newValue {
                adoptFirstSuggestion(for: oldValue)
                removeIfEmptyStop(oldValue)
            }
            guard let newValue, newValue != .number else {
                stationFetchTask?.cancel()
                stationSuggestions = []
                return
            }
            stationSuggestions = []
            scheduleStationFetch(for: newValue)
            if newValue == firstStationField { loadNearbyStations() }
        }
        .onChange(of: recentSearches) { _, searches in RecentSearches.stations.save(searches) }
        .onChange(of: recentNumbers) { _, numbers in RecentSearches.trainNumbers.save(numbers) }
        .onChange(of: solutionID_selected) { _, newId in
            prefetchTask?.cancel()
            guard let newId,
                  searchType == .stations,
                  addTrainStep == .chooseTrain,
                  let solution = selectedSolution, solution.id == newId else { return }

            prefetchTask = Task {
                let prepared = await SolutionSegmentResolver.resolveAll(solution.trackableSegments)
                guard !Task.isCancelled else { return }
                prefetchedSegments[newId] = prepared
            }
        }
        .onChange(of: solutionsFetched) { _, _ in
            prefetchTask?.cancel()
            prefetchedSegments = [:]
        }
        // the return moves with the outbound, keeping the time between them,
        // so it's never left on a day before it
        .onChange(of: dateSelected) { old, new in
            guard includesReturn else { return }
            returnDate = max(returnDate.addingTimeInterval(new.timeIntervalSince(old)), new)
        }
        // runs after the update that gave the steps their new direction, so the
        // step leaving slides out the way the one arriving slides in
        .onChange(of: stepRequest) { _, request in
            guard let request else { return }
            withAnimation(stepFades ? .smooth : .snappy) {
                addTrainStep = request.step
                stepRequestChanges()
            }
            stepRequestChanges = {}
        }
    }

    // MARK: - Subviews

    @ViewBuilder private var stepContent: some View {
        switch addTrainStep {
        case .addTrain:
            addTrainView
                // it only ever leaves forward; set here rather than left to the
                // direction it came back in from, which had it sliding out to the
                // right after a back
                .transition(.asymmetric(
                    insertion: stepTransition,
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))

        case .chooseTrain:
            chooseTrainView
                .transition(stepTransition)

        case .chooseStops:
            chooseStopsView
                .transition(stepTransition)

        case .chooseDate:
            ScrollView {
                DatePicker("", selection: $dateSelected, in: Date()..., displayedComponents: [.date])
                    .datePickerStyle(.graphical)

                Color.clear
                    .frame(height: 80)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .padding(.horizontal, 8)
            .transition(stepTransition)
        }
    }

    @ToolbarContentBuilder private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button(action: leadingToolbarAction) {
                Image(systemName: addTrainStep == .addTrain ? "xmark" : "chevron.left")
                    .contentTransition(.symbolEffect(.replace.downUp.wholeSymbol, options: .nonRepeating))
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: nextButtonAction) {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: nextButtonIcon)
                }
            }
            .buttonStyle(.glassProminent)
            .disabled(!buttonIsActive)
        }

        ToolbarItem(placement: .principal) {
            principalTitle
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard addTrainStep == .chooseTrain && searchType == .stations else { return }
                    HapticFeedback.select()
                    showDatePickerPopover = true
                }
                .popover(isPresented: $showDatePickerPopover) {
                    VStack(spacing: 8) {
                        DatePicker("", selection: $dateSelected, displayedComponents: [.date])
                            .datePickerStyle(.graphical)
                            .labelsHidden()

                        DatePicker("Time", selection: $dateSelected, displayedComponents: [.hourAndMinute])
                    }
                    .padding()
                    .presentationDetents([.medium])
                    .onDisappear {
                        Task { await fetchSolutions() }
                    }
                }
        }
    }

    /// Forward pushes the next step in from the trailing edge, back brings the
    /// previous one in from the leading edge.
    private var stepTransition: AnyTransition {
        if stepFades { return .opacity }
        return .asymmetric(
            insertion: .move(edge: stepMovesForward ? .trailing : .leading),
            removal: .move(edge: stepMovesForward ? .leading : .trailing)
        )
    }

    private var principalTitle: some View {
        VStack(spacing: 0) {
            Text(addTrainStep.title)
                .font(.headline)
                .fontDesign(appFontDesign)
                .contentTransition(.numericText(value: Double(addTrainStep.hashValue)))
                .animation(.snappy, value: addTrainStep)

            if addTrainStep == .chooseTrain && searchType == .stations {
                dateSubtitle
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fontDesign(appFontDesign)
                    .contentTransition(.numericText(value: dateSelected.timeIntervalSince1970))
                    .animation(.snappy, value: dateSelected)
            }
        }
    }

    // MARK: - Actions

    private func leadingToolbarAction() {
        guard !isSaving else { return }
        HapticFeedback.tap()

        if addTrainStep != .addTrain {
            backButtonAction()
        } else if focusedField != nil {
            focusedField = nil
        } else {
            dismiss()
        }
    }

    private func resetFormState() {
        clearResults()
        trainNumber = ""
        trips = [[StationEntry(), StationEntry()]]
        stationDrag = nil
        stationSuggestions = []
        stationFetchTask?.cancel()
        dateSelected = Date()
        addTrainStep = .addTrain
    }

    /// Forgets what the last search found and picked.
    private func clearResults() {
        prefetchTask?.cancel()
        trainsFetched = [:]
        trainID_selected = nil
        solutionsFetched = []
        solutionID_selected = nil
        resetLegSelection()
        prefetchedSegments = [:]
        isSaving = false
        fetchState = .idle
    }

    private func backButtonAction() {
        switch addTrainStep {
        case .addTrain:
            focusedField = nil

        case .chooseTrain:
            // with stops or a return, back steps through the pages first
            if isMultiLeg && combinedSolution != nil { return reopenLastPage() }
            if isMultiLeg && legPage > 0 { return move(toPage: legPage - 1) }

            focusedField = nil

            // takes the results with it, so the page leaving keeps them
            go(to: .addTrain, changes: clearResults)

            // pick up where the search was typed, once the step has slid back in
            let field = searchType == .number ? FocusField.number : trips.first?.last.map { .station($0.id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard addTrainStep == .addTrain else { return }
                focusedField = field
            }

        case .chooseStops:
            go(to: .chooseTrain) {
                stopsFetched = []
                stopsSelected = []
            }

        case .chooseDate:
            go(to: .chooseStops) { dateSelected = Date() }
        }
    }

    func nextButtonAction() {
        switch addTrainStep {
        case .addTrain where trainID_selected == nil:
            HapticFeedback.confirm()
            focusedField = nil
            go(to: .chooseTrain)

            if searchType == .number {
                Task { await fetchTrains() }
            } else {
                rememberSearch()
                Task { await fetchSolutions() }
            }

        case .chooseTrain where searchType == .stations:
            // a solution is fully specified, so it's saved directly
            guard !isSaving, selectedSolution != nil else { return }
            HapticFeedback.impactHeavy()
            isSaving = true
            Task {
                await saveSolution()
                dismiss()
            }

        case .chooseTrain:
            HapticFeedback.confirm()
            go(to: .chooseStops)
            stopsFetched += selectedTrain["stops"] as? [[String: Any]] ?? []

        case .chooseStops:
            HapticFeedback.confirm()
            go(to: .chooseDate)

        case .addTrain, .chooseDate:
            HapticFeedback.impactHeavy()
            saveTrain()
            dismiss()
        }
    }

    /// Moves to another step with the same slide as the Choose Train pages.
    /// The direction lands in its own update first, so the step leaving already
    /// carries the transition that matches it; `changes` go with the slide, so
    /// that step keeps showing what it had on its way out. A dispatch to the next
    /// turn wasn't enough: it could land before the first update, and a step
    /// going back then left the way the last one had come in.
    func go(to step: AddTrainStep, changes: @escaping () -> Void = {}) {
        stepMovesForward = step.order > addTrainStep.order
        // a new search always opens on its placeholder, and one that found
        // nothing leaves on it
        stepFades = (step == .chooseTrain && stepMovesForward)
            || (addTrainStep == .chooseTrain && fetchState != .success)
        stepRequestChanges = changes
        stepRequest = StepRequest(step: step)
    }
}

// MARK: - Previews

extension AddTrainView {
    init(
        previewView: AddTrainStep,
        stopsFetched: [[String: Any]] = [],
        stopsSelected: [[String: Any]] = [],
        departureStation: String = "",
        focusInitially: Bool = false
    ) {
        self.focusInitially = focusInitially
        self._addTrainStep = State(initialValue: previewView)
        self._stopsFetched = State(initialValue: stopsFetched)
        self._stopsSelected = State(initialValue: stopsSelected)
        self._trips = State(initialValue: [[StationEntry(name: departureStation), StationEntry()]])
    }

    // preview helper for the "Choose Train" step (number search → trains, stations search → solutions)
    init(
        previewView: AddTrainStep,
        searchType: SearchType,
        fetching: FetchState,
        trainsFetched: [UUID: [String: Any]] = [:],
        solutionsFetched: [Solution] = [],
        expandedSolutionID: UUID? = nil,
        selectedSolutionID: UUID? = nil
    ) {
        self._addTrainStep = State(initialValue: previewView)
        self._searchType = State(initialValue: searchType)
        self._fetchState = State(initialValue: fetching)
        self._trainsFetched = State(initialValue: trainsFetched)
        self._solutionsFetched = State(initialValue: solutionsFetched)
        self._expandedSolutionID = State(initialValue: expandedSolutionID)
        self._solutionID_selected = State(initialValue: selectedSolutionID)
    }
}
