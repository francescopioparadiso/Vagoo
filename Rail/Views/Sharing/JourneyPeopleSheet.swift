import CloudKit
import CoreData
import SwiftUI

/// Who follows a train: invites people by the email or phone number of their iCloud
/// account, shows who is in, and removes them.
struct JourneyPeopleSheet: View {
    // MARK: - Properties

    let train: Train
    let stops: [Stop]

    @Environment(\.dismiss) private var dismiss

    @State private var share: CKShare?
    /// Their names and photos in Contacts, by participant.
    @State private var cards: [String: ContactLookup.Card] = [:]
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var address = ""
    @State private var problem: String?
    @State private var removed: CKShare.Participant?
    @FocusState private var isAddressFocused: Bool

    // MARK: - Computed

    private var trimmedAddress: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var people: [CKShare.Participant] {
        share?.participants.filter { $0.role != .owner } ?? []
    }

    /// The invitation's link, while someone has yet to join.
    private var invitation: URL? {
        people.contains { $0.acceptanceStatus == .pending } ? share?.url : nil
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Email or phone number", text: $address)
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isAddressFocused)
                            .onSubmit(invite)

                        if isWorking { ProgressView() }
                    }
                } footer: {
                    Text(problem ?? String(localized: "They see this train in Today until the day is over. Your seats are not shared."))
                        .foregroundStyle(problem == nil ? Color.secondary : Color.red)
                }

                if !people.isEmpty {
                    Section("People") {
                        ForEach(people, id: \.participantID) { person in
                            row(person)
                        }
                    }
                } else if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }

                if let invitation {
                    Section {
                        ShareLink(item: invitation, preview: SharePreview("Vagoo", image: Self.icon)) {
                            Label("Send Invitation", systemImage: "paperplane")
                        }
                    } footer: {
                        Text("They open it to see this train in Today.")
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .navigationTitle("Invite people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: invite) {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(trimmedAddress.isEmpty || isWorking)
                    .accessibilityLabel("Invite")
                }
            }
            .fontDesign(appFontDesign)
            .alert(
                "Remove \(removed.map(name) ?? "")?",
                isPresented: Binding(get: { removed != nil }, set: { if !$0 { removed = nil } }),
                presenting: removed
            ) { person in
                Button("Remove", role: .destructive) { remove(person) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This train disappears from their Today.")
            }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
        .task(id: people.map(\.participantID)) { await lookUpPeople() }
    }

    // MARK: - Subviews

    private func row(_ person: CKShare.Participant) -> some View {
        HStack(spacing: 12) {
            PersonAvatar(name: name(person), photo: cards[person.participantID]?.photo)
            Text(name(person))
                .lineLimit(1)
            Spacer()
            Text(person.acceptanceStatus == .accepted ? "Following" : "Invited")
                .foregroundStyle(.secondary)
        }
        .swipeActions {
            Button("Remove", systemImage: "trash") { removed = person }
                .tint(.red)
        }
    }

    private static let icon = JourneySharing.appIcon.map(Image.init(uiImage:)) ?? Image(systemName: "tram.fill")

    /// As in Contacts. iCloud gives a name only for some; the others go by what they were
    /// invited with.
    private func name(_ person: CKShare.Participant) -> String {
        if let card = cards[person.participantID], !card.name.isEmpty { return card.name }
        let identity = person.userIdentity
        let name = identity.nameComponents?.formatted() ?? ""
        return name.isEmpty ? identity.lookupInfo?.emailAddress ?? identity.lookupInfo?.phoneNumber ?? "iCloud" : name
    }

    // MARK: - Actions

    private func load() async {
        // the demo train is in nobody's iCloud
        guard !ScreenshotMode.isActive else {
            isLoading = false
            isAddressFocused = true
            return
        }
        share = try? await JourneySharing.shared.share(of: train.id)
        isLoading = false
        if people.isEmpty { isAddressFocused = true }

        // someone may be joining right now
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, !isWorking, share != nil else { continue }
            if let current = try? await JourneySharing.shared.share(of: train.id), !isWorking { share = current }
        }
    }

    /// Asks for Contacts here if the onboarding didn't: now there is someone to recognise.
    private func lookUpPeople() async {
        guard !people.isEmpty, await ContactLookup.requestAccess() else { return }
        for person in people {
            let identity = person.userIdentity
            cards[person.participantID] = await ContactLookup.card(
                email: identity.lookupInfo?.emailAddress,
                phone: identity.lookupInfo?.phoneNumber,
                name: identity.nameComponents?.formatted() ?? ""
            )
        }
    }

    private func invite() {
        guard !trimmedAddress.isEmpty else { return }
        run {
            share = try await JourneySharing.shared.invite(trimmedAddress, to: train, stops: stops)
            address = ""
        }
    }

    private func remove(_ person: CKShare.Participant) {
        guard let share else { return }
        run { self.share = try await JourneySharing.shared.remove(person, from: share, trainID: train.id) }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !isWorking, !ScreenshotMode.isActive else { return }
        HapticFeedback.confirm()
        isWorking = true
        problem = nil
        Task {
            do {
                try await action()
                HapticFeedback.success()
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}

#Preview {
    let container = AppStore.makeInMemoryContainer()
    let train = Train(id: UUID(), logo: "FR", number: "9923", identifier: "", provider: "trenitalia", last_update_time: Date(), delay: 0, direction: "", issue: "")

    Color(uiColor: .systemBackground)
        .sheet(isPresented: .constant(true)) { JourneyPeopleSheet(train: train, stops: []) }
        .environment(\.managedObjectContext, container.viewContext)
}
