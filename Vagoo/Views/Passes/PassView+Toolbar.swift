import SwiftUI

extension PassView {
    @ToolbarContentBuilder var toolbarItems: some ToolbarContent {
        // the close button doubles as the way out of selection mode,
        // which frees the trailing slot up for "Select All"
        ToolbarItem(placement: .navigationBarLeading) {
            Button {
                if isSelecting {
                    HapticFeedback.tap()
                    endSelection()
                } else {
                    dismiss()
                }
            } label: {
                if isSelecting {
                    Text("Cancel")
                        .fontDesign(appFontDesign)
                } else {
                    Image(systemName: "xmark")
                }
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                HapticFeedback.tap()
                withAnimation(.snappy) {
                    if isSelecting {
                        toggleSelectAll()
                    } else {
                        editMode = .active
                    }
                }
            } label: {
                Text(selectionActionTitle)
                    .contentTransition(.numericText())
                    .fontDesign(appFontDesign)
            }
            .disabled(isSelecting && filteredPasses.isEmpty)
        }

        if isSelecting {
            ToolbarItem(placement: .bottomBar) {
                Button(role: .destructive) {
                    HapticFeedback.tap()
                    confirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(.red)
                .disabled(selectedPassIDs.isEmpty)
                .confirmationDialog(
                    selectedPassIDs.count == 1 ? "Delete 1 pass?" : "Delete \(selectedPassIDs.count) passes?",
                    isPresented: $confirmingDelete,
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) { deleteSelectedPasses() }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("This can't be undone.")
                }
            }

            ToolbarSpacer(.flexible, placement: .bottomBar)

            ToolbarItem(placement: .bottomBar) {
                Button {
                    shareSelectedPasses()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(selectedPasses.isEmpty || selectedPasses.allSatisfy { ($0.pdf?.isEmpty ?? true) })
            }
        }

        if !isSelecting {
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Section("Status") {
                    ForEach([PassFilter.active, PassFilter.expired], id: \.self) { filter in
                        // a toggle has its own checkmark, beside the circle
                        Toggle(isOn: Binding {
                            passFilter == filter
                        } set: { isOn in
                            HapticFeedback.select()
                            withAnimation(.snappy) {
                                passFilter = isOn ? filter : .all
                                refreshDisplayedPasses()
                            }
                        }) {
                            Label {
                                Text(filter.text)
                            } icon: {
                                Image.menuIcon("circle.fill", color: filter == .active ? .systemGreen : .systemRed)
                            }
                        }
                    }
                }

                if availableYears.count > 1 {
                    Section("Year") {
                        ForEach(availableYears, id: \.self) { year in
                            Button {
                                HapticFeedback.select()
                                withAnimation(.snappy) {
                                    if selectedYears.contains(year) {
                                        selectedYears.remove(year)
                                    } else {
                                        selectedYears.insert(year)
                                    }
                                    refreshDisplayedPasses()
                                }
                            } label: {
                                Label {
                                    Text(verbatim: String(year))
                                } icon: {
                                    if selectedYears.contains(year) { Image(systemName: "checkmark") }
                                }
                                .foregroundStyle(selectedYears.contains(year) ? Color.blue : Color.primary)
                            }
                        }
                    }
                }

                // the last is on top, as the menu opens upwards
                if isFiltering {
                    ControlGroup {
                        Button(role: .destructive) {
                            HapticFeedback.select()
                            withAnimation(.snappy) {
                                passFilter = .all
                                selectedYears = []
                                refreshDisplayedPasses()
                            }
                        } label: {
                            Label("Clear filter", systemImage: "trash")
                        }
                    }
                }
            } label: {
                HStack {
                    Image(systemName: isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.horizontal.3.decrease")
                        .font(isFiltering ? .title2 : .headline)
                        .padding(.horizontal, isFiltering ? -2 : 0)
                        .foregroundStyle(isFiltering ? .blue : .primary)
                }
                .fontDesign(appFontDesign)
            }
        }

        ToolbarSpacer(.fixed, placement: .bottomBar)

        DefaultToolbarItem(kind: .search, placement: .bottomBar)

        // fixed, not flexible: a flexible one takes the room the search field
        // would otherwise grow into, up to the plus button
        ToolbarSpacer(.fixed, placement: .bottomBar)

        ToolbarItem(placement: .bottomBar) {
            Button {
                HapticFeedback.confirm()
                passFormPresentation = .new
            } label: {
                Image(systemName: "plus")
            }
        }
        }
    }
}
