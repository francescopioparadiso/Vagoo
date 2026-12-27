import SwiftUI
import CoreData
import WidgetKit
import StoreKit

struct SeatsView: View {
    // MARK: - Types

    private enum SeatFormPresentation: Identifiable {
        case new
        case edit(Seat)

        var id: String {
            switch self {
            case .new:
                return "new"
            case .edit(let seat):
                return seat.id.uuidString
            }
        }

        var seatToEdit: Seat? {
            if case .edit(let seat) = self { return seat }
            return nil
        }
    }

    // MARK: - Properties

    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) var requestReview
    @Environment(\.managedObjectContext) private var viewContext
    @Stored private var allSeats: [Seat]
    @Stored private var profiles: [UserProfile]

    let train: Train
    let seats: [Seat]
    let initialSeatID: UUID?

    @State private var searchText = ""
    @State private var seatFormPresentation: SeatFormPresentation?

    /// With `addsSeatIfEmpty`, a train with no seat yet — added by hand, with no
    /// ticket — opens straight on the form for its first one. It is set here, in
    /// the first state, rather than in `onAppear`: the form is then part of the
    /// sheet's first frame instead of waiting for the sheet to finish appearing.
    init(train: Train, seats: [Seat], initialSeatID: UUID?, addsSeatIfEmpty: Bool = false) {
        self.train = train
        self.seats = seats
        self.initialSeatID = initialSeatID
        let asksForFirstSeat = addsSeatIfEmpty && seats.isEmpty && initialSeatID == nil
        _seatFormPresentation = State(initialValue: asksForFirstSeat ? .new : nil)
    }

    // MARK: - Computed

    private var namePlaceholder: String {
        var nameCount: [String: Int] = [:]
        for seat in allSeats {
            nameCount[seat.name, default: 0] += 1
        }
        return nameCount.max(by: { $0.value < $1.value })?.key ?? ""
    }

    private var sortedSeats: [Seat] {
        seats.sorted { lhs, rhs in
            if lhs.carriage != rhs.carriage {
                return lhs.carriage.localizedStandardCompare(rhs.carriage) == .orderedAscending
            } else if lhs.number != rhs.number {
                return lhs.number.localizedStandardCompare(rhs.number) == .orderedAscending
            } else {
                return lhs.name < rhs.name
            }
        }
    }

    private var filteredSeats: [Seat] {
        sortedSeats.filter { matches($0, searchText: searchText) }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                if seats.isEmpty {
                    ContentUnavailableView(
                        "No seats added",
                        systemImage: "airplaneseat",
                        description: Text("Add a new seat using the button below.")
                    )
                    .foregroundStyle(.secondary)
                    .fontDesign(appFontDesign)
                } else if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filteredSeats.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .foregroundStyle(Color.secondary)
                        .fontDesign(appFontDesign)
                } else {
                    List {
                        Section {
                            ForEach(filteredSeats) { seat in
                                seatRow(seat: seat)
                            }
                            .onDelete { offsets in
                                deleteSeats(at: offsets, from: filteredSeats)
                            }
                        } header: {
                            HStack(spacing: 4) {
                                Text(filteredSeats.count, format: .number)
                                    .contentTransition(.numericText(value: Double(filteredSeats.count)))
                                Text(filteredSeats.count == 1 ? "seat" : "seats")
                            }
                            .animation(.snappy, value: filteredSeats.count)
                        }
                        .fontDesign(appFontDesign)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .all)
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(32)
                    .scrollIndicators(.hidden)
                }
            }
            .navigationTitle("Your Seats")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }

                DefaultToolbarItem(kind: .search, placement: .bottomBar)

                // fixed, not flexible, so the search field grows up to the plus button
                ToolbarSpacer(.fixed, placement: .bottomBar)

                ToolbarItem(placement: .bottomBar) {
                    Button {
                        HapticFeedback.confirm()
                        seatFormPresentation = .new
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search seats")
            .sheet(item: $seatFormPresentation) { presentation in
                SeatFormSheet(
                    train: train,
                    seatToEdit: presentation.seatToEdit,
                    namePlaceholder: namePlaceholder,
                    isFirstSeatForTrain: seats.isEmpty && presentation.seatToEdit == nil,
                    accountName: profiles.primary?.name ?? ""
                )
                .presentationDetents([.large])
            }
            .onAppear {
                ReviewManager.shared.requestReviewIfAppropriate(action: requestReview)

                if let initialID = initialSeatID, let seat = seats.first(where: { $0.id == initialID }) {
                    seatFormPresentation = .edit(seat)
                }
            }
        }
        .background(appBackgroundColor.ignoresSafeArea())
    }

    // MARK: - Subviews

    /// Who sits there, then the coach and the seat. A button, so the whole row opens the ticket.
    private func seatRow(seat: Seat) -> some View {
        Button {
            HapticFeedback.tap()
            seatFormPresentation = .edit(seat)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "figure.seated.seatbelt")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                Text(seat.name)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                HStack(spacing: 12) {
                    if seats.contains(where: { !$0.carriage.isEmpty }) {
                        seatDetail(seat.carriage, icon: "train.side.rear.car", label: "Carriage", widest: "00")
                    }
                    if seats.contains(where: { !$0.number.isEmpty }) {
                        seatDetail(seat.number, icon: "carseat.left.fill", label: "Seat", widest: "000")
                    }
                }
                .foregroundStyle(Color.secondary)
                // a long name gives way, never these
                .fixedSize()
            }
            .fontDesign(appFontDesign)
            .padding(.vertical, 4)
        }
    }

    /// Takes the room of `widest` whatever the value, even with none, so the icons
    /// line up from one row to the next.
    private func seatDetail(_ value: String, icon: String, label: LocalizedStringKey, widest: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.footnote)
                .accessibilityLabel(Text(label))
            Text(widest)
                .hidden()
                .overlay(alignment: .leading) {
                    Text(value).fixedSize()
                }
        }
        .monospacedDigit()
        .opacity(value.isEmpty ? 0 : 1)
        .accessibilityHidden(value.isEmpty)
    }

    // MARK: - Actions

    private func matches(_ seat: Seat, searchText: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return true }

        let searchableFields = [
            seat.name,
            seat.carriage,
            seat.number,
        ]

        return searchableFields.contains { $0.lowercased().contains(query) }
    }

    private func deleteSeats(at offsets: IndexSet, from list: [Seat]) {
        withAnimation(.snappy) {
            for index in offsets {
                viewContext.delete(list[index])
            }
            try? viewContext.save()
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

#Preview("Populated List") {
    let container = AppStore.makeInMemoryContainer()

    let mockTrain = Train(
        id: UUID(),
        logo: "trenitalia",
        number: "9607",
        identifier: "FR9607",
        provider: "trenitalia",
        last_update_time: Date(),
        delay: 0,
        direction: "Napoli Centrale",
        issue: ""
    )

    let seat1 = Seat(id: UUID(), trainID: mockTrain.id, name: "Pierpaolo", carriage: "1", number: "2D", image: UIImage(named: "sample_code")?.pngData())
    let seat2 = Seat(id: UUID(), trainID: mockTrain.id, name: "Davide", carriage: "1", number: "7B", image: UIImage(named: "sample_code")?.pngData())
    let seat3 = Seat(id: UUID(), trainID: mockTrain.id, name: "Andrea", carriage: "1", number: "8C", image: UIImage(named: "sample_code")?.pngData())

    container.viewContext.insert(mockTrain)
    container.viewContext.insert(seat1)
    container.viewContext.insert(seat2)
    container.viewContext.insert(seat3)

    return SeatsView(train: mockTrain, seats: [seat1, seat2, seat3], initialSeatID: nil)
        .environment(\.managedObjectContext, container.viewContext)
        .environment(\.locale, Locale(identifier: "it"))
}

#Preview("Empty State") {
    let container = AppStore.makeInMemoryContainer()

    let mockTrain = Train(
        id: UUID(),
        logo: "italo",
        number: "9923",
        identifier: "IT9923",
        provider: "italo",
        last_update_time: Date(),
        delay: 5,
        direction: "Milano Centrale",
        issue: ""
    )

    container.viewContext.insert(mockTrain)

    return SeatsView(train: mockTrain, seats: [], initialSeatID: nil)
        .environment(\.managedObjectContext, container.viewContext)
}
