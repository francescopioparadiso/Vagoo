import SwiftUI

extension AddTrainView {
    /// Search, sort and filter, kept outside the pages so the bottom bar holds
    /// still while the pages slide underneath it.
    func withSolutionTools(_ content: some View) -> some View {
        content
            .searchable(text: $solutionSearchText, prompt: "Search solutions")
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    solutionSortMenu.disabled(combinedSolution != nil)
                }
                ToolbarSpacer(.fixed, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) { solutionFilterMenu }
                ToolbarSpacer(.fixed, placement: .bottomBar)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
    }

    private var solutionSortMenu: some View {
        Menu {
            ForEach([SolutionSortField.duration, .price], id: \.self) { field in
                Button {
                    HapticFeedback.select()
                    withAnimation(.smooth) { cycleSort(field) }
                } label: {
                    Text(field.title)
                    if let sort = solutionSort, sort.field == field {
                        Text(sort.title)
                        Image.menuIcon(field.icon, color: .systemBlue)
                    } else {
                        Image(systemName: field.icon)
                    }
                }
            }

            if solutionSort != nil {
                ControlGroup {
                    Button(role: .destructive) {
                        HapticFeedback.select()
                        withAnimation(.smooth) { solutionSort = nil }
                    } label: {
                        Label("Clear order", systemImage: "trash")
                    }
                }
            }
        } label: {
            Image(systemName: solutionSort?.field.selectedIcon ?? "arrow.up.arrow.down")
                .font(solutionSort == nil ? .headline : .title2)
                .foregroundStyle(solutionSort == nil ? Color.primary : Color.blue)
        }
    }

    private var solutionFilterMenu: some View {
        let facets = solutionFacets
        let filters = $solutionFilters.animation(.smooth)

        return Menu {
            if !facets.priceLimits.isEmpty {
                limitMenu(.price, limits: facets.priceLimits, selection: filters.maxPrice)
            }
            if !facets.durationLimits.isEmpty {
                limitMenu(.duration, limits: facets.durationLimits, selection: filters.maxDuration)
            }
            if facets.changeOptions.count > 1 {
                Menu {
                    ForEach(facets.changeOptions, id: \.self) { option in
                        Toggle(changeCountLabel(option), isOn: filters.changes[contains: option])
                    }
                } label: {
                    Text("Changes")
                    if !solutionFilters.changes.isEmpty {
                        Text(verbatim: solutionFilters.changes.sorted().map { $0 >= 3 ? "3+" : "\($0)" }.joined(separator: ", "))
                    }
                    filterIcon("tram.fill", isActive: !solutionFilters.changes.isEmpty)
                }
            }
            if facets.hasHighSpeed {
                Toggle(isOn: filters.isHighSpeedOnly) {
                    Text("High-speed only")
                    filterIcon("gauge.with.dots.needle.67percent", isActive: solutionFilters.isHighSpeedOnly)
                }
            }

            // last, so it's on top of a menu that opens upwards
            if solutionFilters.isActive {
                ControlGroup {
                    Button(role: .destructive) {
                        HapticFeedback.select()
                        withAnimation(.smooth) { solutionFilters = SolutionFilters() }
                    } label: {
                        Label("Clear filters", systemImage: "trash")
                    }
                }
            }
        } label: {
            Image(systemName: solutionFilters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                .font(solutionFilters.isActive ? .title2 : .headline)
                .foregroundStyle(solutionFilters.isActive ? Color.blue : Color.primary)
        }
        .disabled(facets.isEmpty)
        .accessibilityLabel("Filters")
    }

    /// The most a journey may cost or take, chosen from the values found.
    private func limitMenu(_ field: SolutionSortField, limits: [Double], selection: Binding<Double?>) -> some View {
        Menu {
            Picker(field.title, selection: selection) {
                Text("Any").tag(Double?.none)
                ForEach(limits, id: \.self) { limit in
                    Text("Up to \(limitText(limit, field))").tag(Double?.some(limit))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(field.title)
            if let limit = selection.wrappedValue {
                Text("Up to \(limitText(limit, field))")
            }
            filterIcon(field.icon, isActive: selection.wrappedValue != nil)
        }
    }

    private func filterIcon(_ name: String, isActive: Bool) -> Image {
        isActive ? .menuIcon(name, color: .systemBlue) : Image(systemName: name)
    }

    private func limitText(_ limit: Double, _ field: SolutionSortField) -> String {
        field == .price
            ? "\(activeSolutions.first?.currency ?? "\u{20AC}")\(Int(limit))"
            : journeyDuration(minutes: Int(limit))
    }

    /// ascending → descending → off
    private func cycleSort(_ field: SolutionSortField) {
        guard let current = solutionSort, current.field == field else {
            solutionSort = SolutionSort(field: field, isAscending: true)
            return
        }
        solutionSort = current.isAscending ? SolutionSort(field: field, isAscending: false) : nil
    }
}
