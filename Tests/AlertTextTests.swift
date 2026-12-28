import Foundation
import Testing

@testable import Vagoo

/// What the alerts say in each situation: no emoji, and a delay only when there is one.
@MainActor
struct AlertTextTests {
    private let date = Calendar.current.date(bySettingHour: 8, minute: 12, second: 0, of: .now)!
    private var time: String { date.formatted(.dateTime.hour().minute()) }

    @Test("A departure says the train, then where and when")
    func departure() {
        let onTime = AlertText.departure(train: "FR 9612", station: "Torino", date: date, delay: 0, lead: 1800)
        #expect(onTime.title.hasPrefix("FR 9612 "))
        #expect(onTime.body == "Torino · \(time)")
        #expect(AlertText.departure(train: "FR 9612", station: "Torino", date: date, delay: 12, lead: 1800).body == "Torino · \(time) (+12 min)")
    }

    @Test("An arrival says the station, then when")
    func arrival() {
        let onTime = AlertText.arrival(station: "Roma", date: date, delay: 0, lead: 1200)
        #expect(onTime.title.hasPrefix("Roma "))
        #expect(onTime.body.hasSuffix(time))
        #expect(AlertText.arrival(station: "Roma", date: date, delay: 12, lead: 1200).body.hasSuffix("\(time) (+12 min)"))
    }

    @Test("A pass says how long is left, in the singular for a day", arguments: [1, 3])
    func pass(days: Int) {
        let text = AlertText.pass(name: "Pass", expiry: date, daysLeft: days)
        #expect(text.title.hasPrefix("Pass: "))
        #expect(text.title.contains("\(days)"))
        #expect(!text.title.contains("1 days"))
        #expect(text.body.contains(date.formatted(.dateTime.day().month(.wide))))
    }
}
