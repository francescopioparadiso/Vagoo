import Contacts
import CoreLocation
import EventKit
import SwiftUI

/// What iOS asks the person before Vagoo can use it.
enum Permission: CaseIterable {
    case calendar, contacts, notifications, location

    /// By name, in the language of the device.
    static var sorted: [Permission] {
        allCases.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var title: String {
        switch self {
        case .calendar: String(localized: "Calendar")
        case .contacts: String(localized: "Contacts")
        case .notifications: String(localized: "Notifications")
        case .location: String(localized: "Location")
        }
    }

    var icon: String {
        switch self {
        case .calendar: "calendar"
        case .contacts: "person.crop.circle"
        case .notifications: "bell"
        case .location: "location"
        }
    }
}

/// The answers given so far, for the pages in Settings › Permissions.
@Observable
final class Permissions {
    enum Access {
        case allowed, limited, denied, notAsked

        var title: LocalizedStringKey {
            switch self {
            case .allowed: "Allowed"
            case .limited: "Limited"
            case .denied: "Not Allowed"
            case .notAsked: "Not Asked"
            }
        }
    }

    // MARK: - Properties

    static let shared = Permissions()

    private(set) var access: [Permission: Access] = [:]

    private init() { readAccess() }

    // MARK: - Methods

    /// Reads every answer again: they can change in the Settings app.
    func refresh() async {
        readAccess()
        access[.notifications] = switch await NotificationManager.shared.authorizationStatus() {
        case .authorized, .provisional, .ephemeral: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// Shows the system's question. It only comes up once: after that, only the Settings app
    /// can change the answer.
    func ask(for permission: Permission) async {
        switch permission {
        case .calendar: _ = await CalendarManager.shared.requestAccess()
        case .contacts: await ContactLookup.requestAccess()
        case .notifications: _ = await NotificationManager.shared.requestAccess()
        case .location: await askForLocation()
        }
        await refresh()
    }

    // MARK: - Helpers

    /// The ones that answer at once.
    private func readAccess() {
        access[.calendar] = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .writeOnly: .limited
        case .notDetermined: .notAsked
        default: .denied
        }
        access[.contacts] = switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: .allowed
        case .limited: .limited
        case .notDetermined: .notAsked
        default: .denied
        }
        access[.location] = switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// The question stays up for as long as the session does, so it waits for the answer.
    private func askForLocation() async {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        while CLLocationManager().authorizationStatus == .notDetermined, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }
}
