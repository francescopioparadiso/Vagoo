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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.managedObjectContext) private var viewContext

    @State private var selectedSection: MainTab = .today
    @State private var deepLinks = DeepLinkRouter.shared
    @State private var pendingRouteTask: Task<Void, Never>?
    @State private var searchText = ""
    @State private var navigationPath: [Train] = []

    @Stored private var profiles: [UserProfile]
    @Stored private var trains: [Train]
    @Stored private var stops: [Stop]
    @Stored private var seats: [Seat]
    @State private var profileSheet = false
    @State private var addTrainSheet = false
    @State private var addPassSheet = false
    @State private var openPrincipalPassQR = false
    @State private var stationBoardSheet = false
    @State private var assistantSheet = false
    /// Kept here, so closing the chat doesn't lose it.
    @State private var assistant = AssistantChat()
    /// Passed by previews and screenshots, so one can be taken at any hour and still show
    /// the journeys where the mock data puts them.
    private let previewNow: Date?

    init(previewNow: Date? = nil) {
        self.previewNow = previewNow
    }

    @State private var ticketTrainID: UUID? = nil
    @State private var ticketSeatID: UUID? = nil
    @State private var showTicketView = false
    @State private var scrollToNextStation = false
    /// The Duo reserves a strip down the right bezel, folded or opened out, and the
    /// system moves the toolbar's buttons into it, one above the other. Other
    /// iPhones have no such inset, so the toolbar keeps its top and bottom bars.
    @State private var hasBezelStrip = false
    /// How wide the list's column is, for the assistant's bar under it.
    @State private var listWidth: CGFloat = 0
    private let cloudSync = CloudSyncMonitor.shared
    @AppStorage(Onboarding.doneKey) private var isOnboarded = false

    // MARK: - Computed

    /// Today is searched by asking, on the devices that can; the others keep the search field.
    private var showsAssistant: Bool { selectedSection == .today && AssistantChat.isAvailable }

    @ViewBuilder
    private var assistantLabel: some View {
        if hasBezelStrip && horizontalSizeClass != .regular {
            // the strip only takes icons
            Image(systemName: "sparkles")
        } else {
            // one text, icon included: a label built from several views is left out of the toolbar
            Text("\(Text(Image(systemName: "sparkles")))  \(Text("Ask Vagoo").foregroundStyle(.secondary))")
                // a toolbar button doesn't stretch by itself: this is what the two beside it leave
                .frame(width: listWidth - 208, alignment: .leading)
        }
    }

    @ToolbarContentBuilder
    private var searchToolbarItem: some ToolbarContent {
        if showsAssistant, listWidth > 0 {
            ToolbarItem(placement: .bottomBar) {
                Button {
                    HapticFeedback.confirm()
                    assistantSheet = true
                } label: {
                    assistantLabel
                }
                .accessibilityLabel("Ask Vagoo")
            }
        } else if !showsAssistant {
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
    }

    @ToolbarContentBuilder
    private var boardToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Button {
                HapticFeedback.tap()
                stationBoardSheet = true
            } label: {
                Image(systemName: "tablecells")
            }
            .fontDesign(appFontDesign)
        }
    }

    @ToolbarContentBuilder
    private var profileToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            // the toolbar pulls the button in; the strip does not
            ProfileToolbarButton(profileSheet: $profileSheet)
                .padding(.trailing, hasBezelStrip ? 0 : -4)
        }
    }

    @ToolbarContentBuilder
    private var mainToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            sectionMenu
        }
        .blendedToolbarItemBackground()
        
        if !hasBezelStrip {
            passToolbarItem
            profileToolbarItem
            bottomToolbar
        } else if horizontalSizeClass == .regular {
            // In the strip the buttons stack in the order they are declared. Opened out:
            // passes on their own, one spacer, then the profile, and the bottom bar runs
            // along the list's column as on any iPhone.
            passToolbarItem

            ToolbarSpacer(.fixed, placement: .topBarTrailing)

            profileToolbarItem
            bottomToolbar
        } else {
            // Folded: the profile, one spacer, then passes. The system shrinks the search
            // field to a magnifier above the timetable button, with the one spacer of the
            // strip between.
            profileToolbarItem

            ToolbarSpacer(.fixed, placement: .topBarTrailing)

            passToolbarItem
            searchToolbarItem

            ToolbarSpacer(.fixed, placement: .bottomBar)

            boardToolbarItem
            addToolbarItem
        }
    }

    /// Timetables, search, then add.
    @ToolbarContentBuilder
    private var bottomToolbar: some ToolbarContent {
        boardToolbarItem

        ToolbarSpacer(.fixed, placement: .bottomBar)

        searchToolbarItem

        ToolbarSpacer(.fixed, placement: .bottomBar)

        addToolbarItem
    }

    @ToolbarContentBuilder
    private var passToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                HapticFeedback.confirm()
                addPassSheet = true
            } label: {
                Image(systemName: "ticket")
            }
        }
    }

    @ToolbarContentBuilder
    private var addToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Button {
                HapticFeedback.confirm()
                addTrainSheet = true
            } label: {
                Image(systemName: "plus")
            }
        }
    }

    /// A key, not a String: `Text(String)` is the verbatim overload, so the title
    /// stayed English while the menu beside it translated.
    private var sectionTitle: LocalizedStringKey {
        selectedSection == .today ? "Today" : "Past"
    }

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

    private var sectionMenu: some View {
        Menu {
            sectionButton(.today, "Today", systemImage: "calendar.day.timeline.leading")
            sectionButton(.past, "Past", systemImage: "clock.arrow.circlepath")
        } label: {
            // Keep a stable max-width footprint (Today + chevron) so iOS 26's
            // menu morph doesn't clip the label when the title gets wider.
            ZStack(alignment: .leading) {
                sectionMenuLabel("Today")
                    .opacity(0)
                    .accessibilityHidden(true)

                sectionMenuLabel(sectionTitle)
            }
            .fixedSize()
        }
        .menuStyle(.borderlessButton)
        .buttonStyle(.plain)
    }

    private func sectionButton(_ section: MainTab, _ title: LocalizedStringKey, systemImage: String) -> some View {
        Button(title, systemImage: selectedSection == section ? "checkmark" : systemImage) {
            HapticFeedback.select()
            selectedSection = section
        }
    }

    private func sectionMenuLabel(_ title: LocalizedStringKey) -> some View {
        HStack(alignment: .center, spacing: 4) {
            Text(title)
                .font(.title).fontWeight(.bold).fontDesign(appFontDesign)

            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Actions

    private func closeEverything(over section: MainTab) {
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

    private func consumePendingDeepLink() {
        guard let url = deepLinks.pending else { return }
        deepLinks.pending = nil
        handleOpenURL(url)
    }

    private func handleOpenURL(_ url: URL) {
        if url.scheme == "railapp" && url.host == "view-pass" {
            openPrincipalPassQR = true
            if !addPassSheet {
                addPassSheet = true
            }
            return
        }

        guard url.scheme == "railapp",
              url.host == "view-ticket" || url.host == "view-train",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let trainIDItem = components.queryItems?.first(where: { $0.name == "trainID" }),
              let trainIDValue = trainIDItem.value,
              let trainID = UUID(uuidString: trainIDValue) else {
            return
        }

        let seatID = components.queryItems?
            .first(where: { $0.name == "seatID" })?.value
            .flatMap(UUID.init(uuidString:))
        let wantsTicket = url.host == "view-ticket"
        let fromLiveActivity = components.queryItems?
            .first(where: { $0.name == "source" })?.value == TrainActivityLinks.liveActivitySource

        // A link can arrive over anything that happens to be open — a board sheet,
        // an import sheet — so clear the way to the journey it names.
        closeEverything(over: .today)

        // Then push, and only then. Asking for the journey in the same turn races
        // the sheet on its way out and arrives at an empty details screen.
        pendingRouteTask?.cancel()
        pendingRouteTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            ticketSeatID = seatID
            showTicketView = wantsTicket
            scrollToNextStation = fromLiveActivity
            ticketTrainID = trainID
        }
    }
}

private struct ProfileToolbarButton: View {
    // MARK: - Properties

    @Stored private var profiles: [UserProfile]
    @Binding var profileSheet: Bool
    @State private var profileImage: UIImage?

    // MARK: - Body

    var body: some View {
        Button {
            HapticFeedback.confirm()
            profileSheet = true
        } label: {
            Group {
                if let profileImage {
                    Image(uiImage: profileImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.crop.circle")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32, height: 32)
                }
            }
        }
        .onAppear { refreshImage() }
        .onChange(of: profiles.primary?.photo) { _, _ in refreshImage() }
    }

    // MARK: - Actions

    private func refreshImage() {
        let photoData = profiles.primary?.photo
        Task {
            let image = await Task.detached(priority: .utility) {
                photoData.flatMap { UIImage(data: $0) }
            }.value
            await MainActor.run {
                profileImage = image
            }
        }
    }
}

#Preview("Content View") {
    ContentView(previewNow: PreviewMockData.moment)
        .environment(\.managedObjectContext, PreviewMockData.makeContainer().viewContext)
        .environment(\.locale, Locale(identifier: "it"))
}
