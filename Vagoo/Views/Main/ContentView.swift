import SwiftUI
import CoreData
import StoreKit

enum MainTab: Hashable {
    case past
    case today
}

struct ContentView: View {
    // MARK: - Properties

    @Environment(\.requestReview) var requestReview
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.managedObjectContext) private var viewContext

    @State var selectedSection: MainTab = .today
    @State var deepLinks = DeepLinkRouter.shared
    @State var pendingRouteTask: Task<Void, Never>?
    @State private var searchText = ""
    @State private var navigationPath: [Train] = []

    @Stored var profiles: [UserProfile]
    @Stored private var trains: [Train]
    @Stored private var stops: [Stop]
    @Stored private var seats: [Seat]
    @State var profileSheet = false
    @State var addTrainSheet = false
    @State var addPassSheet = false
    @State var openPrincipalPassQR = false
    @State var stationBoardSheet = false
    @State var assistantSheet = false
    /// Kept here, so closing the chat doesn't lose it.
    @State private var assistant = AssistantChat()
    /// Passed by previews and screenshots, so one can be taken at any hour and still show
    /// the journeys where the mock data puts them.
    private let previewNow: Date?

    init(previewNow: Date? = nil) {
        self.previewNow = previewNow
    }

    @State var ticketTrainID: UUID? = nil
    @State var ticketSeatID: UUID? = nil
    @State var showTicketView = false
    @State var scrollToNextStation = false
    /// The Duo reserves a strip down the right bezel, folded or opened out, and the
    /// system moves the toolbar's buttons into it, one above the other. Other
    /// iPhones have no such inset, so the toolbar keeps its top and bottom bars.
    @State var hasBezelStrip = false
    /// How wide the list's column is, for the assistant's bar under it.
    @State var listWidth: CGFloat = 0
    private let cloudSync = CloudSyncMonitor.shared
    @AppStorage(Onboarding.doneKey) private var isOnboarded = false

    // MARK: - Body

    var body: some View {
        navigationRoot
            .background(appBackgroundColor.ignoresSafeArea())
            .handlesSharedTrains { section in
                // surface the imported journey instead of leaving it buried
                closeEverything(over: section)
            }
            .onChange(of: selectedSection) { _, _ in
                navigationPath = []
                searchText = ""
            }
            .onChange(of: trains.count) { _, _ in
                // whoever shared the train on screen may have taken it back
                navigationPath.removeAll { $0.managedObjectContext == nil }
            }
            .onAppear(perform: handleAppear)
            .alert(
                "Fetching iCloud Data",
                isPresented: Binding(
                    // only on an empty app: with trains already here the download runs quietly
                    get: { cloudSync.showsFetchAlert && trains.isEmpty && isOnboarded },
                    set: { if !$0 { cloudSync.dismissAlert() } }
                )
            ) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Your trains and passes are being downloaded from iCloud. They will appear in a moment.")
            }
            .task {
                await UserProfile.maintainSyncedProfile(in: viewContext)
            }
            .onChange(of: profiles.count) { _, _ in
                UserProfile.reconcile(in: viewContext, createIfNeeded: false)
            }
            .sheet(isPresented: $profileSheet) {
                ProfileView()
            }
            .sheet(isPresented: $addTrainSheet) {
                AddTrainView(focusInitially: true)
            }
            .sheet(isPresented: $addPassSheet) {
                PassView(openPrincipalPassQR: openPrincipalPassQR)
            }
            .onChange(of: addPassSheet) { _, isPresented in
                if !isPresented {
                    openPrincipalPassQR = false
                }
            }
            .sheet(isPresented: $stationBoardSheet) {
                StationBoardView()
            }
            .sheet(isPresented: $assistantSheet) {
                AssistantView(chat: assistant) { train in
                    assistantSheet = false
                    navigationPath = [train]
                }
            }
            .onOpenURL(perform: handleOpenURL)
            .onChange(of: deepLinks.pending) { _, _ in consumePendingDeepLink() }
    }

    // MARK: - Subviews

    /// A wide window, like the iPhone Duo opened out or an iPad, gets the list on the
    /// left and the journey on the right; a narrow one pushes the journey over the list.
    @ViewBuilder
    private var navigationRoot: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitRoot
            } else {
                stackRoot
            }
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.safeAreaInsets.trailing > 40
        } action: { hasStrip in
            hasBezelStrip = hasStrip && UIDevice.current.userInterfaceIdiom == .phone
        }
    }

    private var stackRoot: some View {
        NavigationStack(path: $navigationPath) {
            sectionContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(appBackgroundColor)
                .navigationDestination(for: Train.self) { train in
                    journeyDetails(train)
                }
                .toolbar { mainToolbar }
        }
    }

    /// Deeper than the journey's background, so the list reads as its own column.
    private static let sidebarBackground = Color(.systemGray5)

    private var splitRoot: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sectionContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Self.sidebarBackground)
                .environment(\.sidebarBackground, Self.sidebarBackground)
                // A row opens its journey in the right-hand column, not on top of the list.
                .environment(\.selectTrain) { train in navigationPath = [train] }
                // The list is always there, so there is nothing to show or hide.
                .toolbar(removing: .sidebarToggle)
                .toolbar { mainToolbar }
                .navigationSplitViewColumnWidth(min: 380, ideal: 420, max: 480)
        } detail: {
            NavigationStack {
                if let train = navigationPath.last {
                    journeyDetails(train)
                        .id(train.id)
                } else {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.quaternary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(appBackgroundColor)
                }
            }
        }
    }

    private func journeyDetails(_ train: Train) -> some View {
        DetailsView(
            train: train,
            showTicketInitially: $showTicketView,
            ticketSeatID: $ticketSeatID,
            scrollToNextStation: $scrollToNextStation
        )
        .environment(\.hasBezelStrip, hasBezelStrip)
    }

    private var sectionContent: some View {
        ZStack {
            // on a view of its own: on the lists, coming and going would rebuild them
            if !showsAssistant {
                Color.clear
                    .searchable(text: $searchText, prompt: "Search")
            }

            PastView(
                ticketTrainID: $ticketTrainID,
                ticketSeatID: $ticketSeatID,
                showTicketView: $showTicketView,
                searchText: $searchText,
                navigationPath: $navigationPath,
                isActive: selectedSection == .past
            )
            .opacity(selectedSection == .past ? 1 : 0)
            .allowsHitTesting(selectedSection == .past)

            TodayView(
                ticketTrainID: $ticketTrainID,
                ticketSeatID: $ticketSeatID,
                showTicketView: $showTicketView,
                searchText: $searchText,
                navigationPath: $navigationPath,
                isActive: selectedSection == .today,
                previewNow: previewNow
            )
            .opacity(selectedSection == .today ? 1 : 0)
            .allowsHitTesting(selectedSection == .today)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { listWidth = $0 }
    }

    // MARK: - Actions

    func closeEverything(over section: MainTab) {
        withAnimation(.snappy) {
            profileSheet = false
            addTrainSheet = false
            addPassSheet = false
            stationBoardSheet = false
            assistantSheet = false
            navigationPath = []
            selectedSection = section
        }
    }

    private func handleAppear() {
        // A tap that launched the app parks its link before this view exists, and
        // onChange never fires for a value that was already there.
        consumePendingDeepLink()

        ReviewManager.shared.requestReviewIfAppropriate(action: requestReview)

        // Asked for here, at the app's own front door, rather than left to wait on
        // the Today list's first task: whichever train is running right now should
        // have its Live Activity up before the app is even navigated anywhere.
        let currentTrains = trains.filter { !$0.isJoined }
        let currentStops = stops
        let currentSeats = seats
        Task {
            await TrainActivityManager.shared.sync(trains: currentTrains, stops: currentStops, seats: currentSeats)
        }
    }

}

#Preview("Content View") {
    ContentView(previewNow: PreviewMockData.moment)
        .environment(\.managedObjectContext, PreviewMockData.makeContainer().viewContext)
        .environment(\.locale, Locale(identifier: "it"))
}
