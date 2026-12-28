import CoreData
import SwiftUI

/// The chat with the assistant: what was asked, what it answered, and the trips, trains
/// and timetables it found.
struct AssistantView: View {
    // MARK: - Properties

    let chat: AssistantChat
    /// Opens one of the person's own trains.
    let onOpen: (Train) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext
    @Stored private var trains: [Train]
    @Stored private var stops: [Stop]
    @Stored private var seats: [Seat]

    @State private var text = ""
    @State private var addStates: [UUID: TripOptionCard.AddState] = [:]
    @FocusState private var isFocused: Bool

    private static let examples: [LocalizedStringResource] = [
        "Turin to Bari on Friday, back on Monday",
        "Is my next train on time?",
        "Departures from Milano Centrale"
    ]

    // MARK: - Computed

    /// Changes with each message, and each time an answer gets something new to show.
    private var answerSize: [Int] {
        guard let last = chat.messages.last else { return [] }
        return [chat.messages.count, last.trips.count, last.trains.count, last.board.count, last.text.isEmpty ? 0 : 1]
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(chat.messages) { message in
                            row(message)
                                .id(message.id)
                        }
                        if chat.isAnswering { waiting }
                    }
                    .padding(16)
                }
                // the question goes to the top and its answer grows below it
                .onChange(of: answerSize) {
                    guard let question = chat.messages.last(where: \.isMine) else { return }
                    withAnimation(.smooth) { proxy.scrollTo(question.id, anchor: .top) }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .background(appBackgroundColor)
            .overlay { if chat.messages.isEmpty { welcome } }
            .safeAreaBar(edge: .bottom) { inputBar }
            .navigationTitle("Ask Vagoo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New chat", systemImage: "square.and.pencil", action: restart)
                        .disabled(chat.messages.isEmpty)
                }
            }
        }
        .fontDesign(appFontDesign)
        .onAppear {
            chat.savedTrains = savedTrains
            chat.prepare()
            if chat.messages.isEmpty { isFocused = true }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func row(_ message: AssistantChat.Message) -> some View {
        if message.isMine {
            Text(message.text)
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Color.accentColor, in: .rect(cornerRadius: 20))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
        } else if !message.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(message.trips) { option in
                    TripOptionCard(option: option, state: addStates[option.id] ?? .idle) { add(option) }
                }

                ForEach(message.trains) { train in
                    trainCard(train)
                }

                if !message.text.isEmpty {
                    Text(message.text)
                        .textSelection(.enabled)
                }

                if !message.board.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(message.board) { train in
                            StationBoardRow(train: train)
                            if train.id != message.board.last?.id { Divider() }
                        }
                    }
                    .chatCard()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A saved train looks as it does in Today, and opens the same way.
    @ViewBuilder
    private func trainCard(_ train: AssistantTrain) -> some View {
        if train.isSaved, let saved = trains.first(where: { $0.id == train.id }) {
            let trainStops = stops.filter { $0.id == saved.id }.sorted { $0.ref_time < $1.ref_time }
            Button {
                HapticFeedback.tap()
                onOpen(saved)
            } label: {
                ListView(train: saved, stops: trainStops, summary: StopSummary.calculate(in: trainStops))
                    .chatCard(.vertical, 8)
            }
            .buttonStyle(.plain)
        } else if !train.isSaved {
            AssistantTrainRow(train: train)
                .chatCard()
        }
    }

    private var waiting: some View {
        HStack(spacing: 8) {
            ProgressView()
            if let activity = chat.activity { Text(activity) }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private var welcome: some View {
        VStack(spacing: 12) {
            ForEach(Self.examples, id: \.key) { example in
                Button {
                    send(String(localized: example))
                } label: {
                    Text(example)
                        .font(.subheadline)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color(.secondarySystemGroupedBackground), in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Where do you want to go?", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($isFocused)
                .submitLabel(.send)
                // a vertical field takes return as a new line
                .onChange(of: text) { _, new in
                    if new.hasSuffix("\n") { send(new) }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))

            Button {
                chat.isAnswering ? chat.stop() : send(text)
            } label: {
                Image(systemName: chat.isAnswering ? "stop.fill" : "arrow.up")
                    .fontWeight(.semibold)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .disabled(!chat.isAnswering && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(chat.isAnswering ? "Stop answering" : "Send")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    // MARK: - Actions

    private func send(_ message: String) {
        text = ""
        isFocused = false
        HapticFeedback.tap()
        chat.send(message)
    }

    private func restart() {
        chat.restart()
        addStates = [:]
        isFocused = true
    }

    /// Keeps the trip: its trains go in Today or among the next ones, as from Add Train.
    private func add(_ option: TripOption) {
        guard let first = option.journeys.first else { return }
        HapticFeedback.confirm()
        addStates[option.id] = .adding
        Task {
            let whole = option.journeys.dropFirst().reduce(first) { $0.followed(by: $1) }
            let segments = await SolutionSegmentResolver.resolveAll(whole.trackableSegments)
            JourneyService.save(segments, in: viewContext)
            try? viewContext.save()
            reloadWidgetTimelines()
            HapticFeedback.success()
            addStates[option.id] = .added
        }
    }

    /// The person's own trains that match, the next ones first.
    private func savedTrains(_ search: String, past: Bool) -> [AssistantTrain] {
        let items = past
            ? TrainListBuilder.pastItems(trains: trains, stops: stops)
            : TrainListBuilder.todayItems(trains: trains, stops: stops)
        return items.filter { TrainListBuilder.matches($0, searchText: search) }.map { item in
            AssistantTrain(
                id: item.id,
                logo: item.train.logo,
                number: item.train.number,
                origin: item.summary.first.name,
                destination: item.summary.last.name,
                departure: item.summary.first.dep_time_id,
                arrival: item.summary.last.arr_time_id,
                delay: item.train.delay,
                seats: seats.filter { $0.trainID == item.id }
                    .map { String(localized: "\($0.name): coach \($0.carriage), seat \($0.number)") }
                    .joined(separator: ", ")
            )
        }
    }
}

extension View {
    /// The card a trip, a train or a timetable is on in the chat.
    func chatCard(_ edges: Edge.Set = .all, _ padding: CGFloat = 16) -> some View {
        self.padding(edges, padding)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }
}

#Preview {
    AssistantView(chat: AssistantChat()) { _ in }
        .environment(\.managedObjectContext, PreviewMockData.makeContainer().viewContext)
}
