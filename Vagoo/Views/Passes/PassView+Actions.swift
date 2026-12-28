import SwiftUI
import CoreData
import WidgetKit

extension PassView {
    func tap(_ pass: Pass) {
        HapticFeedback.tap()
        guard isSelecting else {
            passFormPresentation = .edit(pass)
            return
        }
        // while selecting, the whole row toggles the pass; the tick alone was
        // the only reliable target because this gesture swallowed the rest
        withAnimation(.snappy) {
            if selectedPassIDs.remove(pass.id) == nil { selectedPassIDs.insert(pass.id) }
        }
    }

    /// The starred pass is the one the widget shows.
    func toggleStar(of pass: Pass) {
        HapticFeedback.impactHeavy()
        withAnimation(.snappy) { star(pass.is_principal ? nil : pass) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func star(_ starred: Pass?) {
        for pass in passes where pass.is_principal != (pass === starred) { pass.is_principal.toggle() }
        try? viewContext.save()
    }

    /// Drops the status filter when a pass arrives that it would hide — adding an
    /// expired pass while "Active" is on would otherwise look like nothing happened.
    func revealNewPassesIfHidden() {
        let current = Set(passes.map(\.id))
        let added = current.subtracting(knownPassIDs)
        knownPassIDs = current

        if passes.contains(where: { added.contains($0.id) && !passFilter.matches($0) }) {
            withAnimation(.snappy) { passFilter = .all }
        }
        withAnimation(.snappy) { refreshDisplayedPasses() }
        makeOnlyActivePassPrincipal(among: added)
    }

    /// A pass that has just arrived and is the only one still valid is the one the
    /// widget should show, so it is starred without waiting to be swiped. A brief
    /// wait first, so the star is seen to arrive rather than being there on the row's
    /// first frame.
    private func makeOnlyActivePassPrincipal(among added: Set<UUID>) {
        let active = passes.filter(\.isValid)
        guard active.count == 1, let pass = active.first,
              added.contains(pass.id), !pass.is_principal else { return }
        let id = pass.id

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard let pass = passes.first(where: { $0.id == id }),
                  !pass.is_principal else { return }
            HapticFeedback.impactHeavy()
            withAnimation(.snappy) { star(pass) }
            try? await Task.sleep(for: .milliseconds(500))
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func refreshDisplayedPasses() {
        displayedPasses = passes
            .filter { passFilter.matches($0) && (selectedYears.isEmpty || selectedYears.contains($0.startYear)) }
            .sorted { ($0.start_date, $0.expiry_date) > ($1.start_date, $1.expiry_date) }
    }

    func matches(_ pass: Pass, searchText: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return true }

        if pass.name.lowercased().contains(query) {
            return true
        }

        let expiryDate = pass.expiry_date
        let startDate = pass.start_date
        let searchableDates = [
            startDate.formatted(.dateTime.day().month().year()),
            startDate.formatted(date: .abbreviated, time: .omitted),
            startDate.formatted(date: .numeric, time: .omitted),
            expiryDate.formatted(.dateTime.day().month().year()),
            expiryDate.formatted(date: .abbreviated, time: .omitted),
            expiryDate.formatted(date: .long, time: .omitted),
            expiryDate.formatted(date: .numeric, time: .omitted),
            expiryDate.formatted(.dateTime.year()),
            expiryDate.formatted(.dateTime.month(.wide)),
            expiryDate.formatted(.dateTime.month(.abbreviated)),
            expiryDate.formatted(.dateTime.day()),
        ]

        return searchableDates.contains { $0.lowercased().contains(query) }
    }

    func endSelection() {
        withAnimation(.snappy) {
            selectedPassIDs.removeAll()
            editMode = .inactive
        }
    }

    func toggleSelectAll() {
        let selectable = selectablePassIDs
        if allPassesSelected {
            selectedPassIDs.subtract(selectable)
        } else {
            selectedPassIDs.formUnion(selectable)
        }
    }

    func deleteSelectedPasses() {
        let doomed = selectedPasses
        guard !doomed.isEmpty else { return }
        HapticFeedback.impactHeavy()
        withAnimation(.snappy) {
            for pass in doomed { viewContext.delete(pass) }
            selectedPassIDs.removeAll()
            editMode = .inactive
        }
        try? viewContext.save()
        refreshDisplayedPasses()
        reloadWidgetTimelines()
    }

    func shareSelectedPasses() {
        let chosen = selectedPasses
        guard !chosen.isEmpty else { return }
        HapticFeedback.confirm()
        do {
            let result = try PassPDFArchive.makeArchive(from: chosen)
            archive = PassArchiveFile(url: result.url)
        } catch {
            archiveError = error.localizedDescription
        }
    }

    func deletePasses(at offsets: IndexSet, from list: [Pass]) {
        for index in offsets {
            viewContext.delete(list[index])
        }
        try? viewContext.save()
        WidgetCenter.shared.reloadAllTimelines()
        refreshDisplayedPasses()
    }

    /// Reads the linked mailboxes for new passes; each one shows up in the list as soon as
    /// it is saved.
    func fetchNewPasses() async {
        guard let profile = profiles.primary, profile.hasMailbox, !isFetchingPasses else { return }
        withAnimation(.snappy) { isFetchingPasses = true }
        if ScreenshotMode.isActive {
            await PreviewMockData.findPass(in: viewContext)
        } else {
            await EmailPassSyncService.importNewPasses(profile: profile, viewContext: viewContext)
        }
        withAnimation(.snappy) { isFetchingPasses = false }
    }
}
