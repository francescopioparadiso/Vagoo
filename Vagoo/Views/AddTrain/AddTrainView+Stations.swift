import SwiftUI

extension AddTrainView {
    // MARK: - Computed

    private var activeStationQuery: String? {
        guard searchType == .stations,
              let field = focusedField,
              field != .number else { return nil }
        return stationText(for: field)
    }

    /// Whether the field being edited is the empty departure, which is offered the
    /// stations nearby instead of matches.
    private var showsNearbyStations: Bool {
        guard let query = activeStationQuery, focusedField == firstStationField else { return false }
        return query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var showsStationSuggestionBar: Bool {
        guard addTrainStep == .addTrain,
              let query = activeStationQuery else { return false }
        return query.count >= 2 || (showsNearbyStations && !nearbyStations.isEmpty)
    }

    var includesReturn: Bool { trips.count > 1 }

    /// Every trip's stations a pair at a time, each on its trip's own day.
    var journeyLegs: [JourneyLeg] {
        trips.enumerated().flatMap { trip, entries in
            let stations = entries.filter { !$0.code.isEmpty }
            let date = trip == 0 ? dateSelected : returnDate
            return zip(stations, stations.dropFirst()).map { from, to in
                JourneyLeg(origin: from.name, destination: to.name, originCode: from.code, destinationCode: to.code, date: date)
            }
        }
    }

    // MARK: - Form

    var addTrainView: some View {
        Form {
            Section {
                SegmentedPicker(selection: $searchType, values: [.stations, .number]) { $0 == .stations ? "Stations" : "Train number" }
                // sits close under the toolbar, with the breathing room moved
                // below it so the station fields read as a separate group
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            }
            .listSectionSpacing(28)

            if searchType == .stations {
                ForEach(trips.indices, id: \.self) { trip in
                    Section {
                        stationsEditor(trip: trip)
                            .listRowInsets(EdgeInsets())
                            // drawn by the editor instead, so it matches the lines
                            // between the stations
                            .listRowSeparator(.hidden, edges: .bottom)

                        HStack(spacing: 12) {
                            DatePicker("", selection: trip == 0 ? $dateSelected : $returnDate, in: returnRange(trip), displayedComponents: .date)
                                .labelsHidden()
                            DatePicker("", selection: trip == 0 ? $dateSelected : $returnDate, in: returnRange(trip), displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            Spacer(minLength: 0)
                        }
                        // picking a date or time is done with the stations, so
                        // the keyboard goes rather than covering the picker
                        .simultaneousGesture(TapGesture().onEnded { focusedField = nil })
                        .frame(minHeight: stationRowHeight)
                        .listRowSeparator(.hidden, edges: .top)
                        .listRowInsets(EdgeInsets(top: 0, leading: Self.stationGutter, bottom: 0, trailing: 16))
                    } header: {
                        if includesReturn {
                            Text(trip == 0 ? "Outbound" : "Return")
                        }
                    }
                }

                Section {
                    returnButton
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }

                recentSection($recentSearches, repeating: repeatSearch) { search in
                    recentLine(search.departure.name, icon: "arrow.up.right.circle.fill")
                    recentLine(search.arrival.name, icon: "arrow.down.right.circle.fill")
                }
            } else {
                Section {
                    TextField("Train number", text: $trainNumber)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .number)
                }

                recentSection($recentNumbers, repeating: repeatNumber) { number in
                    recentLine(number, icon: "tram.circle.fill")
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .formStyle(.grouped)
        .contentMargins(.top, 8, for: .scrollContent)
        .scrollIndicators(.hidden)
        .fontDesign(appFontDesign)
    }

    /// The last searches, if any: a tap runs one again, a swipe takes it away.
    @ViewBuilder private func recentSection<Search: Hashable, Lines: View>(
        _ searches: Binding<[Search]>,
        repeating search: @escaping (Search) -> Void,
        @ViewBuilder lines: @escaping (Search) -> Lines
    ) -> some View {
        if !searches.wrappedValue.isEmpty {
            Section("Recent searches") {
                ForEach(searches.wrappedValue, id: \.self) { recent in
                    Button {
                        search(recent)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) { lines(recent) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { searches.wrappedValue.remove(atOffsets: $0) }
            }
        }
    }

    /// One line of a recent search: a train's number, or a station with the same
    /// arrows as a train's stops.
    private func recentLine(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    /// Room on the leading side of the station fields, where the buttons that
    /// add a stop sit on the lines between them.
    private static let stationGutter: CGFloat = 44

    /// A trip's stations as one block, so its rows can be dragged around by their
    /// handles, with a button in the gutter to add or remove its stop.
    private func stationsEditor(trip: Int) -> some View {
        let stations = trips[trip]

        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                    stationRow(station, index: index, trip: trip)
                }
            }

            // the lines stay put while the rows move over them
            ForEach(1..<max(stations.count, 1), id: \.self) { index in
                separatorLine
                    .padding(.leading, Self.stationGutter)
                    .offset(y: CGFloat(index) * stationRowHeight)
            }

            // One button for the trip's one stop: a plus on the line between
            // departure and arrival, and once there's a stop a cross in its row
            // to take it out. Two views, so one fades out as the other fades in.
            if stations.count > 2 {
                stopButton(trip: trip, isStop: true)
                    .offset(y: 1.5 * stationRowHeight - Self.stopButtonSize / 2)
                    .transition(.opacity)
            } else {
                stopButton(trip: trip, isStop: false)
                    .offset(y: stationRowHeight - Self.stopButtonSize / 2)
                    .transition(.opacity)
            }
        }
        // Pinned to the top at the height its rows add up to. Left to size itself,
        // the row is resized by the list ahead of the rows' own animation and the
        // content is centred in it meanwhile, which carried departure down and
        // back up; this way only the rows below the new one move.
        .frame(height: CGFloat(stations.count) * stationRowHeight, alignment: .top)
        // the line down to the date, drawn the same as the ones between stations
        .overlay(alignment: .bottom) {
            separatorLine.padding(.leading, Self.stationGutter)
        }
        .coordinateSpace(.named(StationDrag.space(trip)))
    }

    private static let stopButtonSize: CGFloat = 32

    private func stopButton(trip: Int, isStop: Bool) -> some View {
        Button {
            if isStop {
                removeStop(trip: trip, at: 1)
            } else {
                addStop(trip: trip, at: 1)
            }
        } label: {
            Image(systemName: isStop ? "xmark.circle.fill" : "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(isStop ? Color.red : Color.blue)
                .frame(width: Self.stationGutter, height: Self.stopButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isStop ? "Remove Stop" : "Add Stop")
    }

    private var separatorLine: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(height: 1 / displayScale)
    }

    private func stationRow(_ station: StationEntry, index: Int, trip: Int) -> some View {
        let count = trips[trip].count
        let field = FocusField.station(station.id)
        let text = firstLetterCapitalized(stationBinding(station.id))
        let isDragged = stationDrag?.id == station.id
        let placeholder: LocalizedStringKey = index == 0 ? "Departure" : index == count - 1 ? "Arrival" : "Stop"

        return HStack(spacing: 8) {
            TextField(placeholder, text: text)
                .focused($focusedField, equals: field)
                .textInputAutocapitalization(.words)
                // station names aren't words to correct or predict; our own
                // suggestions bar does that job. Without emoji the keyboard also drops
                // the row for its own suggestions, which is otherwise left empty
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(index == count - 1 && trip == trips.count - 1 ? .search : .next)
                .onSubmit { submitStation(station.id) }

            // only on the field being edited: a clear button on every filled row
            // was just noise once both stations were set
            if focusedField == field, !station.name.isEmpty {
                Button {
                    HapticFeedback.tap()
                    text.wrappedValue = ""
                    // stay put so the next station can be typed straight away
                    focusedField = field
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }

            Image(systemName: "line.3.horizontal")
                .font(.body)
                .foregroundStyle(.tertiary)
                .frame(width: 44, height: stationRowHeight)
                .contentShape(Rectangle())
                .highPriorityGesture(reorderGesture(for: station.id, trip: trip))
                .accessibilityLabel("Reorder")
        }
        .padding(.leading, Self.stationGutter)
        .padding(.trailing, 4)
        .frame(height: stationRowHeight)
        .background {
            if isDragged {
                Color(.secondarySystemGroupedBackground)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            }
        }
        .offset(y: isDragged ? stationDrag?.offset(at: index, rowHeight: stationRowHeight) ?? 0 : 0)
        .zIndex(isDragged ? 1 : 0)
        // the row under the finger follows it exactly; only the others animate
        .transaction { if isDragged { $0.animation = nil } }
        .animation(.snappy, value: station.name.isEmpty)
        .animation(.snappy, value: focusedField)
    }

    /// Dragging a row by its handle swaps it past the rows it crosses.
    private func reorderGesture(for id: UUID, trip: Int) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(StationDrag.space(trip)))
            .onChanged { value in
                guard let from = trips[trip].firstIndex(where: { $0.id == id }) else { return }
                if stationDrag?.id != id {
                    stationDrag = StationDrag(id: id, startIndex: from, translation: 0)
                    HapticFeedback.select()
                }
                stationDrag?.translation = value.translation.height

                let steps = Int((value.translation.height / stationRowHeight).rounded())
                let target = min(max((stationDrag?.startIndex ?? from) + steps, 0), trips[trip].count - 1)
                guard target != from else { return }
                HapticFeedback.select()
                withAnimation(.snappy) {
                    trips[trip].move(fromOffsets: [from], toOffset: target > from ? target + 1 : target)
                }
            }
            .onEnded { _ in
                withAnimation(.snappy) { stationDrag = nil }
            }
    }

    @ViewBuilder private var returnButton: some View {
        if includesReturn {
            Button(role: .destructive) {
                HapticFeedback.tap()
                if case .station(let id) = focusedField, trips[1].contains(where: { $0.id == id }) {
                    focusedField = nil
                }
                withAnimation(.snappy) { _ = trips.removeLast() }
            } label: {
                returnLabel("Remove Return", systemImage: "minus")
            }
            // the same tinted glass as the Choose Stops tip
            .buttonStyle(.glassProminent)
            .tint(Color.red.opacity(0.15))
            .foregroundStyle(Color.red)
        } else {
            Button(action: addReturn) {
                returnLabel("Add Return", systemImage: "plus")
            }
            .buttonStyle(.glassProminent)
            .tint(Color.blue.opacity(0.15))
            .foregroundStyle(Color.blue)
        }
    }

    // a Label spaces its icon too far from the title for a button this small
    private func returnLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
    }

    // floating bar shown while typing a station: horizontally scrolling suggestions.
    func suggestionsPill(field: FocusField) -> some View {
        StationSuggestionsBar(
            suggestions: showsNearbyStations ? nearbyStations : stationSuggestions,
            isNearby: showsNearbyStations
        ) { station in
            selectStation(station, field: field)
        }
    }

    // MARK: - Recent searches

    /// Keeps where the outbound starts and ends.
    func rememberSearch() {
        let stations = trips[0].filter { !$0.code.isEmpty }
        guard stations.count >= 2, let from = stations.first, let to = stations.last else { return }
        let search = RecentSearch(
            departure: StationSuggestion(name: from.name, code: from.code),
            arrival: StationSuggestion(name: to.name, code: to.code)
        )
        recentSearches = RecentSearches.adding(search, to: recentSearches)
    }

    /// The same two stations again, on the day and time set above.
    private func repeatSearch(_ search: RecentSearch) {
        trips = [[search.departure, search.arrival].map { StationEntry(name: $0.name, code: $0.code) }]
        nextButtonAction()
    }

    /// The same train again.
    private func repeatNumber(_ number: String) {
        trainNumber = number
        nextButtonAction()
    }

    // MARK: - Editing the stations

    var firstStationField: FocusField? {
        trips.first?.first.map { .station($0.id) }
    }

    /// Which trip a station is in, and where.
    func position(of id: UUID) -> (trip: Int, index: Int)? {
        for (trip, stations) in trips.enumerated() {
            if let index = stations.firstIndex(where: { $0.id == id }) { return (trip, index) }
        }
        return nil
    }

    /// A station's text. Only typing goes through it, so it's where the station
    /// loses its resolved code and looks for new suggestions.
    private func stationBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { position(of: id).map { trips[$0.trip][$0.index].name } ?? "" },
            set: { newValue in
                guard let (trip, index) = position(of: id),
                      trips[trip][index].name != newValue else { return }
                trips[trip][index].name = newValue
                trips[trip][index].code = ""
                guard focusedField == .station(id) else { return }
                scheduleStationFetch(query: newValue, field: .station(id))
            }
        )
    }

    private func addStop(trip: Int, at index: Int) {
        guard trips[trip].count == 2 else { return }
        HapticFeedback.tap()
        let stop = StationEntry()
        withAnimation(.snappy) { trips[trip].insert(stop, at: index) }
        focusedField = .station(stop.id)
    }

    private func removeStop(trip: Int, at index: Int) {
        HapticFeedback.tap()
        if focusedField == .station(trips[trip][index].id) {
            focusedField = nil
        }
        withAnimation(.snappy) { _ = trips[trip].remove(at: index) }
    }

    /// A stop left empty is one the user changed their mind about, so it goes
    /// once they move on. Departure and arrival always stay.
    func removeIfEmptyStop(_ field: FocusField) {
        guard case .station(let id) = field,
              let (trip, index) = position(of: id),
              trips[trip].count > 2,
              index > 0, index < trips[trip].count - 1,
              trips[trip][index].name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        withAnimation(.snappy) { _ = trips[trip].remove(at: index) }
    }

    /// The return can't be picked before the outbound.
    private func returnRange(_ trip: Int) -> PartialRangeFrom<Date> {
        (trip == 0 ? Date.distantPast : dateSelected)...
    }

    /// The way back: the outbound's arrival to its departure, the next day at
    /// the same time.
    private func addReturn() {
        HapticFeedback.tap()
        let outbound = trips[0]
        let back = [outbound.last, outbound.first].map {
            StationEntry(name: $0?.name ?? "", code: $0?.code ?? "")
        }
        returnDate = Calendar.current.date(byAdding: .day, value: 1, to: dateSelected) ?? dateSelected
        withAnimation(.snappy) { trips.append(back) }
    }

    /// Return on a station moves on to the next one, and on the very last runs the search.
    private func submitStation(_ id: UUID) {
        if let first = stationSuggestions.first {
            selectStation(first, field: .station(id))
        } else {
            adoptFirstSuggestion(for: .station(id))
            moveFocus(to: field(after: id))
        }
        // every station resolved: go straight on rather than
        // making the user reach for the toolbar button
        if focusedField == nil, buttonIsActive { nextButtonAction() }
    }

    /// Return hands the focus on to the next station. Done without an animation, so
    /// the rows are not moving while the keyboard is switching fields; a nil focus
    /// (the last station) is the only thing that lowers the keyboard.
    private func moveFocus(to field: FocusField?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { focusedField = field }
    }

    /// The row below, running on into the return; nil after the last.
    func field(after id: UUID) -> FocusField? {
        let all = trips.flatMap { $0 }
        guard let index = all.firstIndex(where: { $0.id == id }), index + 1 < all.count else { return nil }
        return .station(all[index + 1].id)
    }

    private func selectStation(_ station: StationSuggestion, field: FocusField) {
        HapticFeedback.select()
        stationSuggestions = []
        guard case .station(let id) = field, let (trip, index) = position(of: id) else { return }
        trips[trip][index].name = station.name
        trips[trip][index].code = station.code
        moveFocus(to: self.field(after: id))
    }

    /// Commits the top suggestion for a field the user typed into but never
    /// picked from, so the code needed to fetch solutions is still filled in.
    func adoptFirstSuggestion(for field: FocusField) {
        guard let match = stationSuggestions.first else { return }

        guard case .station(let id) = field,
              let (trip, index) = position(of: id),
              trips[trip][index].code.isEmpty,
              !trips[trip][index].name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        trips[trip][index].name = match.name
        trips[trip][index].code = match.code
    }

    private func firstLetterCapitalized(_ source: Binding<String>) -> Binding<String> {
        Binding(
            get: { source.wrappedValue },
            set: { source.wrappedValue = $0.isEmpty ? $0 : $0.prefix(1).uppercased() + $0.dropFirst() }
        )
    }

    // MARK: - Suggestions

    private func stationText(for field: FocusField) -> String {
        switch field {
        case .station(let id): return stationBinding(id).wrappedValue
        case .number: return trainNumber
        }
    }

    /// Looks the stations nearby up once, the first time the departure is edited.
    func loadNearbyStations() {
        guard nearbyStationsTask == nil, nearbyStations.isEmpty else { return }
        nearbyStationsTask = Task {
            nearbyStations = await NearbyStations.suggestions { name in
                StationBoardAPI.best(for: name, among: await TrenitaliaAPI().stationAutocomplete(name: name))
            }
        }
    }

    func scheduleStationFetch(for field: FocusField) {
        let query = stationText(for: field)
        scheduleStationFetch(query: query, field: field)
    }

    func scheduleStationFetch(query: String, field: FocusField) {
        stationFetchTask?.cancel()

        guard query.count >= 2 else {
            stationSuggestions = []
            return
        }

        stationFetchTask = Task(priority: .userInitiated) {
            await fetchStations(for: query, field: field)
        }
    }

    private func fetchStations(for query: String, field: FocusField) async {
        guard query.count >= 2 else {
            await MainActor.run {
                stationSuggestions = []
            }
            return
        }

        guard !Task.isCancelled else { return }
        let results = await StationSearch.stations(matching: query)

        await MainActor.run {
            guard !Task.isCancelled else { return }
            guard focusedField == field else { return }
            guard stationText(for: field) == query else { return }
            stationSuggestions = results
        }
    }
}
