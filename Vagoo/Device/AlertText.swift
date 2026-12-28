import Foundation

/// What the alerts say, for the real ones and the onboarding's picture of them: the title
/// is the one thing to act on, the text one more fact. A delay is a short addition.
enum AlertText {
    typealias Content = (title: String, body: String)

    static func departure(train: String, station: String, date: Date, delay: Int, lead: Double) -> Content {
        (
            String(format: NSLocalizedString("%1$@ leaves in %2$@", comment: "Departure alert title"), train, NotificationSettings.shortLeadDescription(lead)),
            "\(station) · \(time(date))\(late(delay))"
        )
    }

    static func arrival(station: String, date: Date, delay: Int, lead: Double) -> Content {
        (
            String(format: NSLocalizedString("%1$@ in %2$@", comment: "Arrival alert title"), station, NotificationSettings.shortLeadDescription(lead)),
            String(format: NSLocalizedString("Arrives at %@", comment: "Arrival alert body"), time(date)) + late(delay)
        )
    }

    static func pass(name: String, expiry: Date, daysLeft: Int) -> Content {
        (
            String.localizedStringWithFormat(NSLocalizedString("%1$@: %2$lld days left", comment: "Pass alert title"), name, daysLeft),
            String(format: NSLocalizedString("Expires %@", comment: "Pass alert body"), expiry.formatted(.dateTime.day().month(.wide)))
        )
    }

    private static func time(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }
    private static func late(_ delay: Int) -> String { delay > 0 ? " (+\(delay) min)" : "" }
}
