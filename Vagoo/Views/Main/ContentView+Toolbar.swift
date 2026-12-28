import SwiftUI

extension ContentView {
    // MARK: - Bars

    /// Today is searched by asking, on the devices that can; the others keep the search field.
    var showsAssistant: Bool { selectedSection == .today && AssistantChat.isAvailable }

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
    var mainToolbar: some ToolbarContent {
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

    // MARK: - Today or Past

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
}

private struct ProfileToolbarButton: View {
    // MARK: - Properties

    @Stored var profiles: [UserProfile]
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
            profileImage = image
        }
    }
}
