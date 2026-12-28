import SwiftUI
import CoreData
import WidgetKit

struct PassView: View {
    // MARK: - Types

    enum PassFormPresentation: Identifiable {
        case new
        case edit(Pass)

        var id: String { passToEdit?.id.uuidString ?? "new" }

        var passToEdit: Pass? {
            if case .edit(let pass) = self { return pass }
            return nil
        }
    }

    // MARK: - Properties

    @Environment(\.dismiss) var dismiss

    @Environment(\.managedObjectContext) var viewContext
    @Stored var passes: [Pass]
    @Stored var profiles: [UserProfile]

    var openPrincipalPassQR: Bool = false

    @State var displayedPasses: [Pass] = []
    /// Two-finger swipe on the list drives this; a non-empty set swaps the
    /// bottom bar over to the delete and share actions.
    @State var selectedPassIDs: Set<UUID> = []
    @State var editMode: EditMode = .inactive
    @State var confirmingDelete = false
    @State var knownPassIDs: Set<UUID> = []
    @State var selectedYears: Set<Int> = []
    @State var archive: PassArchiveFile?
    @State var archiveError: String?
    @State var searchText = ""
    @State var passFilter: PassFilter = .all
    @State var passFormPresentation: PassFormPresentation? = nil
    /// Whether the mailboxes are being read.
    @State var isFetchingPasses = false
    @State private var fetchTask: Task<Void, Never>?

    // MARK: - Computed

    var filteredPasses: [Pass] {
        displayedPasses.filter { matches($0, searchText: searchText) }
    }

    /// Passes grouped by the year they start in, newest first.
    private var groupedPassSections: [(title: String, passes: [Pass])] {
        Dictionary(grouping: filteredPasses, by: \.startYear)
            .sorted { $0.key > $1.key }
            .map { (String($0.key), $0.value.sorted { $0.start_date > $1.start_date }) }
    }

    var isFiltering: Bool { passFilter != .all || !selectedYears.isEmpty }

    /// Years covered by the saved passes, newest first.
    var availableYears: [Int] {
        Set(passes.map(\.startYear)).sorted(by: >)
    }

    var isSelecting: Bool { editMode.isEditing }

    /// Only what's on screen: a filter or a search narrows what "all" means.
    var selectablePassIDs: Set<UUID> {
        Set(filteredPasses.map(\.id))
    }

    var allPassesSelected: Bool {
        let selectable = selectablePassIDs
        return !selectable.isEmpty && selectable.isSubset(of: selectedPassIDs)
    }

    var selectionActionTitle: LocalizedStringKey {
        guard isSelecting else { return "Select" }
        return allPassesSelected ? "Deselect All" : "Select All"
    }

    var selectedPasses: [Pass] {
        filteredPasses.filter { selectedPassIDs.contains($0.id) }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                if filteredPasses.isEmpty, !isFetchingPasses {
                    // scrolls, so it can be pulled down like the list
                    ScrollView {
                        emptyState.containerRelativeFrame([.horizontal, .vertical])
                    }
                } else {
                    List(selection: $selectedPassIDs) {
                        if isFetchingPasses {
                            Section {
                                EmailFetchingNewestIndicator(title: "Fetching newest passes…")
                                    .frame(maxWidth: .infinity)
                                    .listRowBackground(Color.clear)
                                    .selectionDisabled()
                            }
                        }

                        ForEach(groupedPassSections, id: \.title) { section in
                            Section {
                                ForEach(section.passes) { pass in
                                    PassRow(pass: pass, onTap: { tap(pass) }, onStar: { toggleStar(of: pass) })
                                        .tag(pass.id)
                                        // suppress the red minus beside the selection circle
                                        .deleteDisabled(isSelecting)
                                }
                                .onDelete { offsets in
                                    deletePasses(at: offsets, from: section.passes)
                                }
                            } header: {
                                Text(section.title)
                            } footer: {
                                if section.title == groupedPassSections.last?.title {
                                    Text("Swipe to the right to add the QR code to the widget")
                                }
                            }
                            .fontDesign(appFontDesign)
                        }
                    }
                    .scrollEdgeEffectStyle(.soft, for: .all)
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(32)
                    .scrollIndicators(.hidden)
                    .environment(\.editMode, $editMode)
                }
            }
            .refreshable {
                guard !isFetchingPasses else { return }
                // in a task of its own: the row in the list takes over from the spinner
                fetchTask = Task {
                    // once it is gone: both at the same time make the list jump
                    try? await Task.sleep(for: .seconds(0.4))
                    await fetchNewPasses()
                }
            }
            .navigationTitle("Passes")
            // in the middle of the bar: a large title would move and blink with the pull
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarItems }
            .searchable(text: $searchText, prompt: "Search passes")
            .sheet(item: $archive) { file in
                ActivityShareSheet(items: [file.url]) {
                    try? FileManager.default.removeItem(at: file.url)
                    endSelection()
                }
            }
            .alert("Couldn't share", isPresented: Binding(
                get: { archiveError != nil },
                set: { if !$0 { archiveError = nil } }
            )) {
                Button("OK", role: .cancel) { archiveError = nil }
            } message: {
                Text(archiveError ?? "")
            }
            .sheet(item: $passFormPresentation) { presentation in
                PassFormSheet(passToEdit: presentation.passToEdit) {
                    refreshDisplayedPasses()
                }
            }
        }
        // pulling down refreshes the list, so only the x closes the sheet
        .interactiveDismissDisabled()
        .background(appBackgroundColor.ignoresSafeArea())
        .onAppear {
            // seed so the first insert is the only thing treated as new
            knownPassIDs = Set(passes.map(\.id))
            refreshDisplayedPasses()
            if openPrincipalPassQR, let principal = passes.first(where: \.is_principal) {
                passFormPresentation = .edit(principal)
            }
        }
        .onChange(of: passes.count) { _, _ in revealNewPassesIfHidden() }
        .onChange(of: passFilter) { _, _ in refreshDisplayedPasses() }
        .onDisappear {
            fetchTask?.cancel()
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var emptyState: some View {
        Group {
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filteredPasses.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else if passes.isEmpty {
                ContentUnavailableView(
                    "No passes added",
                    systemImage: "ticket.fill",
                    description: Text("Add a new pass using the button below.")
                )
            } else if filteredPasses.isEmpty {
                ContentUnavailableView {
                    Label(passFilter.emptyState.title, systemImage: passFilter.emptyState.icon)
                } description: {
                    Text(passFilter.emptyState.description)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .foregroundStyle(Color.secondary)
        .fontDesign(appFontDesign)
    }
}

private func passPreview(_ passes: [Pass]) -> some View {
    let container = AppStore.makeInMemoryContainer()
    let account = Emails(provider: .google, email: PreviewCredentials.googleEmail, appPassword: PreviewCredentials.googleAppPassword)
    container.viewContext.insert(UserProfile(name: "Francesco", emails: [account]))
    passes.forEach { container.viewContext.insert($0) }

    return Color(uiColor: .systemBackground)
        .sheet(isPresented: .constant(true)) {
            PassView()
                .environment(\.managedObjectContext, container.viewContext)
        }
}

private func mockPass(_ name: String, monthsLeft: Int) -> Pass {
    Pass(
        id: UUID(),
        name: name,
        expiry_date: Calendar.current.date(byAdding: .month, value: monthsLeft, to: Date())!,
        is_principal: false,
        image: UIImage(named: "sample_code")?.pngData()
    )
}

#Preview("Pass View - Full") {
    passPreview([mockPass("Monthly Pass", monthsLeft: 1), mockPass("Weekly Pass", monthsLeft: 1), mockPass("Monthly Pass", monthsLeft: -1)])
}

#Preview("Pass View - Empty") {
    passPreview([])
}
