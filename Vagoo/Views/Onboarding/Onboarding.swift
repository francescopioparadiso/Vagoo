import CoreData
import SwiftUI
import UserNotifications

/// First launch: welcome, adding a train, the assistant, the Lock Screen, alerts, tickets from the
/// email, the profile, the people invited; then the app. The steps that ask for something can be skipped.
struct Onboarding: View {
    // MARK: - Properties

    let finish: () -> Void

    private enum Step: String, CaseIterable { case welcome, trains, assistant, live, alerts, email, card, contacts }

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Stored private var profiles: [UserProfile]

    /// The assistant only where the app has it, or soon will.
    @State private var steps = Step.allCases.filter { $0 != .assistant || AssistantChat.isExpected }
    /// Also saved, so closing the app halfway comes back to the same page. State, not
    /// AppStorage, whose changes don't animate.
    @State private var step = UserDefaults.standard.string(forKey: Self.stepKey).flatMap(Step.init) ?? .welcome
    /// The profile an email is being added to, while its sheet is open.
    @State private var mailboxProfile: UserProfile?

    // MARK: - First launch

    static let doneKey = "onboarded"
    private static let stepKey = "onboardingStep"
    /// Shown again from the profile's testing row: every page, also the ones already answered.
    static var isReplay = false

    /// Decides once whether this install needs it: whoever already used Vagoo before the
    /// onboarding existed goes straight to their trains. Call before the first view.
    static func prepare() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: doneKey) == nil else { return }
        defaults.set(ReviewManager.hasLaunchedBefore, forKey: doneKey)
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            indicator
                .padding(.top, 8)

            // centred; scrolls only on a screen too short for it
            ViewThatFits(in: .vertical) {
                page.frame(maxHeight: .infinity)
                ScrollView { page.padding(.vertical, 24) }
            }
            // laid out as one, so the incoming page slides with its contents
            .geometryGroup()
            .id(step)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            .padding(.bottom, 24)

            buttons
        }
        .frame(maxWidth: 416)
        .padding(.horizontal, 32)
        // as far from the bottom edge as from the sides
        .padding(.bottom, isSkippable ? 24 : 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .bottom)
        .background(.background)
        .fontDesign(appFontDesign)
        .sensoryFeedback(.selection, trigger: step)
        .onChange(of: step) { UserDefaults.standard.set(step.rawValue, forKey: Self.stepKey) }
        .onAppear { if !steps.contains(step) { step = .welcome } }
        .task {
            guard !Self.isReplay else { return }
            // nothing to ask for once it has been answered
            if await NotificationManager.shared.authorizationStatus() != .notDetermined { skip(.alerts) }
            if profiles.primary?.hasMailbox == true { skip(.email) }
            // picked here, the page stays to show it
            if hasCard, step != .card { skip(.card) }
            if !ContactLookup.canAsk { skip(.contacts) }
        }
        .sheet(item: $mailboxProfile, onDismiss: mailboxClosed) { profile in
            AddEmailSheetView(profile: profile)
        }
    }

    // MARK: - Subviews

    /// One dot per step; the current one is solid and two dots long.
    private var indicator: some View {
        HStack(spacing: 8) {
            ForEach(steps, id: \.self) { item in
                Capsule()
                    .fill(.primary.opacity(item == step ? 1 : 0.25))
                    .frame(width: item == step ? 16 : 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Step \((steps.firstIndex(of: step) ?? 0) + 1) of \(steps.count)"))
    }

    private var page: some View {
        VStack(spacing: step == .welcome ? 32 : 24) {
            switch step {
            case .welcome:
                AppIconView()
                heading("Welcome to Vagoo", "Live trains: times, platforms and seats.")
            case .trains:
                SearchDemo()
                heading("Add Your Trains", "Search by station or train number. Vagoo keeps times, delays and platforms up to date.")
            case .assistant:
                AssistantDemo()
                heading("Ask Vagoo", "Describe your trip: it finds the trains, compares prices and answers about your journeys.")
            case .live:
                LockScreenDemo()
                heading("On the Lock Screen", "From an hour before departure: the next stop, its platform and your seat.")
            case .alerts:
                AlertsDemo()
                heading("Alerts", "Before you depart and before you arrive.")
            case .email:
                TicketDemo()
                heading("Tickets from Your Email", "Trenitalia and Italo tickets become trains with seat and QR code, all on this device.")
            case .card:
                // a tap on the picture picks again
                Button(action: pickCard) { CardDemo(name: hasCard ? profiles.primary?.name : nil, photo: profiles.primary?.photo) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose My Card")
                heading("Your Profile", "Choose your card in Contacts: your name and photo fill in by themselves.")
            case .contacts:
                ContactsDemo()
                heading("People You Invite", "See the name and photo of who follows your train. Contacts stay on this device.")
            }
        }
    }

    private func heading(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The step's action, full width, and Not Now under it when it can be skipped.
    private var buttons: some View {
        VStack(spacing: 12) {
            Button(action: primary) {
                Text(primaryTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)

            if isSkippable {
                Button("Not Now", action: next)
            }
        }
        .controlSize(.large)
    }

    // MARK: - Actions

    /// The steps that ask for something; the profile's no more once it has its card.
    private var isSkippable: Bool {
        switch step {
        case .welcome, .trains, .assistant, .live: false
        case .alerts, .email, .contacts: true
        case .card: !hasCard
        }
    }

    private var hasCard: Bool { profiles.primary?.name.isEmpty == false }

    private var primaryTitle: LocalizedStringKey {
        guard isSkippable else { return "Continue" }
        return switch step {
        case .alerts: "Allow Notifications"
        case .email: "Connect Email"
        case .card: "Choose My Card"
        default: "Allow Access"
        }
    }

    private func primary() {
        guard isSkippable else { return next() }
        switch step {
        case .alerts:
            Task {
                if await NotificationManager.shared.requestAccess() { turnOnAlerts() }
                next()
            }
        case .email:
            mailboxProfile = profile()
        case .card:
            pickCard()
        default:
            Task {
                await ContactLookup.requestAccess()
                next()
            }
        }
    }

    /// iCloud may still be bringing the profile over: one made here is merged into it.
    private func profile() -> UserProfile? {
        profiles.primary ?? UserProfile.reconcile(in: viewContext, createIfNeeded: true)
    }

    /// The card's name and photo become the profile's; one without a photo leaves the old one.
    private func pickCard() {
        ContactPicker.shared.pick { name, photo in
            guard let profile = profile() else { return }
            profile.name = name
            if let photo { profile.photo = photo }
            try? viewContext.save()
        }
    }

    private func turnOnAlerts() {
        guard let profile = profile() else { return }
        var settings = profile.resolvedNotificationSettings
        settings.isEnabled = true
        profile.notificationSettings = settings
        try? viewContext.save()
    }

    /// On to the app if an email was added; closed without one, the page stays.
    private func mailboxClosed() {
        if profiles.primary?.hasMailbox == true { next() }
    }

    private func skip(_ unneeded: Step) {
        if step == unneeded { next() }
        steps.removeAll { $0 == unneeded }
    }

    /// The next step, or the app after the last.
    private func next() {
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else {
            finish()
            Self.isReplay = false
            UserDefaults.standard.removeObject(forKey: Self.stepKey)
            return
        }
        withAnimation(.smooth) { step = steps[index + 1] }
    }
}

#Preview {
    Onboarding {}
        .environment(\.managedObjectContext, PreviewMockData.makeContainer().viewContext)
}
