import SwiftUI

extension AddTrainView {
    // MARK: - Computed

    /// Trains found by number, shown with the same rows as the station search.
    /// Each is a single leg, so nothing here expands.
    private var numberedTrainRows: [(id: UUID, solution: Solution)] {
        trainsFetched.compactMap { id, train in
            let stops = train["stops"] as? [[String: Any]] ?? []
            guard let first = stops.first, let last = stops.last else { return nil }
            let segment = SolutionSegment(
                origin: first["name"] as? String ?? "",
                destination: last["name"] as? String ?? "",
                departureTime: first["ref_time"] as? Date ?? .distantPast,
                arrivalTime: last["ref_time"] as? Date ?? .distantPast,
                logo: train["logo"] as? String ?? "",
                number: train["number"] as? String ?? "",
                stationCode: "",
                isBus: false
            )
            return (id, Solution(segments: [segment]))
        }
        .sorted { $0.solution.departureTime < $1.solution.departureTime }
    }

    var isMultiLeg: Bool {
        searchType == .stations && journeyLegs.count > 1
    }

    /// The journey the checkmark saves.
    var selectedSolution: Solution? {
        if isMultiLeg { return combinedSolution }
        return solutionsFetched.first(where: { $0.id == solutionID_selected })
    }

    /// The list the search, sort and filters work on: the one page on screen.
    var activeSolutions: [Solution] {
        guard isMultiLeg else { return solutionsFetched }
        return combinedSolution == nil ? solutions(onPage: legPage) : []
    }

    var solutionFacets: SolutionFacets { SolutionFacets(solutions: activeSolutions) }

    private var visibleSolutions: [Solution] {
        SolutionQuery.apply(
            to: activeSolutions,
            searchText: solutionSearchText,
            filters: solutionFilters,
            sort: solutionSort
        )
    }

    /// A page's trains: the first as found, every later one only those leaving
    /// once the train picked before it has arrived.
    func solutions(onPage page: Int) -> [Solution] {
        guard legsFetched.indices.contains(page) else { return [] }
        guard page > 0 else { return legsFetched[0] }
        guard legChoices.indices.contains(page - 1) else { return [] }
        let arrival = legChoices[page - 1].arrivalTime
        return legsFetched[page].filter { $0.departureTime > arrival }
    }

    private var liveListState: SolutionListState {
        SolutionListState(
            searchText: solutionSearchText,
            filters: solutionFilters,
            sort: solutionSort,
            expandedID: expandedSolutionID
        )
    }

    private func listState(onPage page: Int) -> SolutionListState {
        // under the finished journey the last page keeps how it was left
        if page == legPage && combinedSolution == nil { return liveListState }
        return pageStates[page] ?? SolutionListState()
    }

    private func visibleSolutions(onPage page: Int) -> [Solution] {
        let solutions = solutions(onPage: page)
        let state = listState(onPage: page)
        return SolutionQuery.apply(
            to: solutions,
            searchText: state.searchText,
            filters: state.filters,
            sort: state.sort
        )
    }

    // MARK: - Pages

    /// Searching, the results and nothing found fade into one another.
    var chooseTrainView: some View {
        ZStack {
            fetchStateContent
                .transition(.opacity)
        }
        .animation(.smooth, value: fetchState)
    }

    @ViewBuilder private var fetchStateContent: some View {
        switch fetchState {
        case .idle:
            EmptyView()

        case .fetching:
            ContentUnavailableView {
                Label {
                    Text(fetchState.title)
                } icon: {
                    Image(systemName: fetchState.icon)
                        .symbolEffect(.breathe.pulse.wholeSymbol, options: .repeat(.continuous))
                }
            } description: {
                Text(fetchState.description)
            }
            .padding()
            .foregroundColor(fetchState.color)

        case .success:
            if isMultiLeg {
                chooseLegsView
            } else if searchType == .stations {
                chooseSolutionView
            } else {
                chooseNumberedTrainView
            }

        case .failure:
            ContentUnavailableView(
                fetchState.title,
                systemImage: fetchState.icon,
                description: Text(fetchState.description)
            )
            .padding()
            .foregroundColor(fetchState.color)
        }
    }

    var chooseNumberedTrainView: some View {
        List {
            ForEach(numberedTrainRows, id: \.id) { row in
                let isSelected = trainID_selected == row.id

                SolutionRow(
                    solution: row.solution,
                    isExpanded: false,
                    priceRank: nil,
                    onToggleExpanded: {}
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !isSaving else { return }
                    HapticFeedback.select()
                    withAnimation(.snappy) {
                        trainID_selected = isSelected ? nil : row.id
                    }
                }
                .listRowBackground(isSelected ? Color.accentColor.opacity(0.06) : nil)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, 80, for: .scrollContent)
        .scrollIndicators(.hidden)
        .disabled(isSaving)
    }

    var chooseSolutionView: some View {
        let visible = visibleSolutions

        return withSolutionTools(solutionPage(visible, of: activeSolutions, state: liveListState, after: dateSelected) {
            solutionRows(visible, expandedID: expandedSolutionID, selectedID: solutionID_selected) { solution in
                withAnimation(.snappy) {
                    solutionID_selected = solutionID_selected == solution.id ? nil : solution.id
                }
            }
        })
    }

    /// The new list fades in over the old one, which stays under it until it's covered:
    /// both fading, they would go dim halfway.
    private static let newList = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.25)),
        removal: .opacity.animation(.linear(duration: 0.01).delay(0.25))
    )

    /// A list of trains, open on the first after `time`. Sorted or filtered, it is a new
    /// one from its start.
    private func solutionPage<Content: View>(
        _ visible: [Solution],
        of all: [Solution],
        state: SolutionListState,
        after time: Date,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ZStack {
            ScrollViewReader { proxy in
                solutionList(showsNoMatches: visible.isEmpty && !all.isEmpty, searchText: state.searchText, content: content)
                    // a later page is rebuilt whenever the train before it changes, so
                    // this runs again once there's something to scroll to
                    .onAppear { scrollToStart(of: visible, sort: state.sort, after: time, proxy: proxy) }
            }
            .id(state.listID)
            .transition(Self.newList)
        }
    }

    /// A search with stops or a return: one page of trains per leg, each
    /// over the one before. Picking a train slides in the next page, and once
    /// the last is picked the rest fall away to leave the one journey.
    var chooseLegsView: some View {
        withSolutionTools(GeometryReader { geometry in
            // the finished journey is one more page, after the last leg's
            let shownPage = combinedSolution == nil ? legPage : searchedLegs.count

            ZStack {
                ForEach(searchedLegs.indices, id: \.self) { page in
                    legPage(page)
                        // a page's trains hang on the one picked before it, so a
                        // different pick there starts the page afresh
                        .id(legChoices.indices.contains(page - 1) ? legChoices[page - 1].id : nil)
                        // a page slides in over the one before, which stays put under it:
                        // a list moved off screen loses the place it was scrolled to
                        .offset(x: CGFloat(max(0, page - shownPage)) * geometry.size.width)
                        .allowsHitTesting(page == shownPage)
                        .accessibilityHidden(page != shownPage)
                }

                // always there, off to the side, so its days are already in
                // place as it slides in; empty until the last train is picked
                journeySummary
                    .offset(x: CGFloat(searchedLegs.count - shownPage) * geometry.size.width)
                    .allowsHitTesting(combinedSolution != nil)
                    .accessibilityHidden(combinedSolution == nil)
            }
        })
    }

    /// Pages stay alive while off screen, so coming back to one finds it
    /// scrolled exactly where it was left.
    func legPage(_ page: Int) -> some View {
        let leg = searchedLegs[page]
        let solutions = solutions(onPage: page)
        let state = listState(onPage: page)
        let visible = visibleSolutions(onPage: page)
        let previous = legChoices.indices.contains(page - 1) ? legChoices[page - 1] : nil

        return solutionPage(visible, of: solutions, state: state, after: leg.date) {
            Section {
                // nothing stays highlighted: a tap moves straight on
                solutionRows(visible, expandedID: state.expandedID, selectedID: nil) { pick($0, onPage: page) }
                if let previous, solutions.isEmpty {
                    ContentUnavailableView(
                        "No trains onward",
                        systemImage: "moon.zzz",
                        description: Text("Nothing leaves \(leg.origin) after \(previous.arrivalTime.formatted(Date.FormatStyle.dateTime.hour().minute())) that day.")
                    )
                    .foregroundStyle(Color.secondary)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            } header: {
                legHeader(from: leg.origin, to: leg.destination)
            }
        }
        // the trains picked so far stay put while this page scrolls under them
        .safeAreaBar(edge: .top) {
            if page > 0 { pickedSoFar(beforePage: page) }
        }
    }

    /// Tapping it goes back a page to change the last train picked.
    @ViewBuilder private func pickedSoFar(beforePage page: Int) -> some View {
        let picked = Array(legChoices.prefix(page))
        if let first = picked.first {
            let journey = picked.dropFirst().reduce(first) { $0.followed(by: $1) }
            VStack(spacing: 12) {
                SolutionRow(
                    solution: journey,
                    isExpanded: pickedSoFarExpanded,
                    priceRank: nil,
                    onToggleExpanded: {
                        HapticFeedback.select()
                        withAnimation(.smooth) { pickedSoFarExpanded.toggle() }
                    }
                )
                if pickedSoFarExpanded {
                    Group {
                        Divider()
                        ForEach(journey.segments.indices, id: \.self) { index in
                            SolutionLegRow(solution: journey, index: index)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
            .contentShape(.rect(cornerRadius: 26))
            .onTapGesture {
                guard !isSaving else { return }
                HapticFeedback.select()
                move(toPage: page - 1)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    /// The finished journey, a section for each day it's travelled on.
    private var journeySummary: some View {
        solutionList(showsNoMatches: false, searchText: "") {
            ForEach(Array(journeyDays.enumerated()), id: \.element.id) { index, day in
                Section {
                    ForEach(SolutionListRow.rows(of: [day]) { expandedDayIDs.contains($0.id) }) { row in
                        // tapping the journey lets it go, back to the last page's trains
                        solutionRow(
                            row,
                            isExpanded: expandedDayIDs.contains(day.id),
                            priceRank: nil,
                            onToggleExpanded: { toggleDayExpanded(day) },
                            onSelect: reopenLastPage
                        )
                    }
                } header: {
                    Text(day.departureTime, format: .dateTime.weekday(.wide).day().month(.wide))
                } footer: {
                    if index == journeyDays.count - 1, combinedSolution?.ticketFares.count ?? 0 > 1 {
                        Text("Priced as separate tickets.")
                    }
                }
            }
        }
    }

    /// "Torino → Firenze": the first word of each name is the town, which is
    /// all the header needs, and full names like Torino Porta Nuova got cut off.
    private func legHeader(from origin: String, to destination: String) -> some View {
        Text(verbatim: "\(town(origin)) → \(town(destination))")
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private func town(_ station: String) -> String {
        station.split(separator: " ").first.map(String.init) ?? station
    }

    /// The solutions, each with its trains under it while it is open: rows of the list
    /// themselves, so it makes room for them its own way and the solution stays as it is.
    private func solutionRows(
        _ solutions: [Solution],
        expandedID: UUID?,
        selectedID: UUID?,
        onSelect: @escaping (Solution) -> Void
    ) -> some View {
        ForEach(SolutionListRow.rows(of: solutions) { $0.id == expandedID }) { row in
            solutionRow(
                row,
                isExpanded: row.solution.id == expandedID,
                priceRank: priceRank(for: row.solution, among: solutions),
                onToggleExpanded: { toggleExpanded(row.solution) },
                onSelect: { onSelect(row.solution) }
            )
            .listRowBackground(row.solution.id == selectedID ? Color.accentColor.opacity(0.06) : nil)
        }
    }

    private func solutionRow(
        _ row: SolutionListRow,
        isExpanded: Bool,
        priceRank: SolutionPriceRank?,
        onToggleExpanded: @escaping () -> Void,
        onSelect: @escaping () -> Void
    ) -> some View {
        // no line between two trains: there's the time to change instead
        let hidesTop = row.leg ?? 0 > 0
        let hidesBottom = row.leg.map { $0 < row.solution.segments.count - 1 } ?? false

        return VStack {
            if let leg = row.leg {
                SolutionLegRow(solution: row.solution, index: leg)
            } else {
                SolutionRow(
                    solution: row.solution,
                    isExpanded: isExpanded,
                    priceRank: priceRank,
                    onToggleExpanded: onToggleExpanded
                )
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isSaving else { return }
            HapticFeedback.select()
            onSelect()
        }
        .listRowInsets(.top, hidesTop ? 0 : nil)
        .listRowSeparator(hidesTop ? .hidden : .automatic, edges: .top)
        .listRowSeparator(hidesBottom ? .hidden : .automatic, edges: .bottom)
    }

    private func solutionList<Content: View>(
        showsNoMatches: Bool,
        searchText: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        List(content: content)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .listStyle(.insetGrouped)
            // as scroll padding rather than a trailing row, so the last solution
            // keeps the section's rounded bottom corners
            .contentMargins(.bottom, 80, for: .scrollContent)
            .scrollIndicators(.hidden)
            .disabled(isSaving)
            .overlay {
                if showsNoMatches {
                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView(
                            "No matching solutions",
                            systemImage: "line.3.horizontal.decrease",
                            description: Text("Clear a filter to see more journeys.")
                        )
                        .foregroundStyle(Color.secondary)
                    } else {
                        ContentUnavailableView.search(text: searchText)
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
    }

    // MARK: - Moving between the pages

    private func toggleExpanded(_ solution: Solution) {
        guard solution.segments.count > 1 else { return }
        HapticFeedback.select()
        withAnimation(.smooth) {
            // opening one closes whichever was open
            expandedSolutionID = expandedSolutionID == solution.id ? nil : solution.id
        }
    }

    private func toggleDayExpanded(_ day: Solution) {
        guard day.segments.count > 1 else { return }
        HapticFeedback.select()
        withAnimation(.smooth) {
            if expandedDayIDs.remove(day.id) == nil { expandedDayIDs.insert(day.id) }
        }
    }

    func pick(_ solution: Solution, onPage page: Int) {
        // a different train here can change which ones are catchable after it
        if legChoices.indices.contains(page), legChoices[page].id != solution.id {
            pageStates = pageStates.filter { $0.key <= page }
        }
        legChoices = Array(legChoices.prefix(page)) + [solution]

        if page == searchedLegs.count - 1 {
            showJourney()
        } else {
            move(toPage: page + 1)
        }
    }

    func move(toPage page: Int) {
        withAnimation(.snappy) {
            // all at once: for a moment the page leaving would take the other's
            // order and filters, and start afresh
            pageStates[legPage] = liveListState
            apply(pageStates[page] ?? SolutionListState())
            legPage = page
            // each page opens on the trains before it folded up
            pickedSoFarExpanded = false
        }
    }

    /// Every train is picked: the rest fall away to leave the one journey.
    private func showJourney() {
        guard let first = legChoices.first else { return }
        let journey = legChoices.dropFirst().reduce(first) { $0.followed(by: $1) }
        // trains leaving on the same day share a section; one that runs past
        // midnight stays with the day it left on
        var days: [Solution] = []
        for choice in legChoices {
            if let last = days.last,
               Calendar.current.isDate(last.departureTime, inSameDayAs: choice.departureTime) {
                days[days.count - 1] = last.followed(by: choice)
            } else {
                days.append(choice)
            }
        }
        pageStates[legPage] = liveListState
        journeyDays = days
        withAnimation(.snappy) {
            combinedSolution = journey
            // open, so the time at each stop shows between the trains
            expandedDayIDs = Set(days.filter { $0.segments.count > 1 }.map(\.id))
        }
        // starts resolving the trains while the journey is looked over
        solutionID_selected = journey.id
    }

    /// Back from the finished journey to the last page's trains.
    func reopenLastPage() {
        withAnimation(.snappy) {
            combinedSolution = nil
            apply(pageStates[legPage] ?? SolutionListState())
        }
        solutionID_selected = nil
    }

    private func apply(_ state: SolutionListState) {
        solutionSearchText = state.searchText
        solutionFilters = state.filters
        solutionSort = state.sort
        expandedSolutionID = state.expandedID
    }

    func resetLegSelection() {
        searchedLegs = []
        legsFetched = []
        legChoices = []
        legPage = 0
        pageStates = [:]
        combinedSolution = nil
        journeyDays = []
        pickedSoFarExpanded = false
        expandedSolutionID = nil
    }

    /// Places a fare on the green-to-red ramp against the others on screen.
    private func priceRank(for solution: Solution, among others: [Solution]) -> SolutionPriceRank? {
        guard let price = solution.price else { return nil }
        let prices = others.compactMap(\.price)
        guard let cheapest = prices.min(), let priciest = prices.max(), cheapest < priciest else { return nil }
        return SolutionPriceRank(position: (price - cheapest) / (priciest - cheapest))
    }

    /// Opens the list on the first train leaving at or after the time asked for; in
    /// another order the first one is what's looked for.
    private func scrollToStart(of solutions: [Solution], sort: SolutionSort?, after time: Date, proxy: ScrollViewProxy) {
        guard sort == nil, let target = solutions.first(where: { $0.departureTime >= time }) else { return }

        DispatchQueue.main.async {
            proxy.scrollTo(SolutionListRow.ID(solution: target.id), anchor: .top)
        }
    }
}
