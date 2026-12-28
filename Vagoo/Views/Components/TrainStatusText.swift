import SwiftUI

/// The words for where a train stands, the same in the list and in its details.
enum TrainStatusText {
    /// "Departure in 1h 5m", or the date when it is more than a day away.
    static func departure(of stop: Stop, now: Date) -> LocalizedStringKey {
        // the live time only counts on the day of the run
        let time = Calendar.current.isDateInToday(stop.dep_time_eff) ? stop.dep_time_eff : stop.dep_time_id
        let left = Calendar.current.dateComponents([.day, .hour, .minute], from: now, to: time)
        let hours = left.hour ?? 0
        let minutes = left.minute ?? 0

        if left.day ?? 0 > 0 { return "Departure on \(time.formatted(date: .abbreviated, time: .omitted))" }
        if hours > 0 && minutes > 0 { return "Departure in \(hours)h \(minutes)m" }
        if hours > 0 && minutes == 0 { return "Departure in \(hours)h" }
        if minutes > 0 { return "Departure in \(minutes)m" }
        return "About to depart"
    }

    /// "Late of 5m", "Early of 5m" or "On time".
    static func delay(_ delay: Int) -> LocalizedStringKey {
        let minutes = abs(delay)
        if delay == 0 { return "On time" }
        if delay < 0 { return minutes >= 60 ? "Early of \(minutes / 60)h \(minutes % 60)m" : "Early of \(minutes)m" }
        return minutes >= 60 ? "Late of \(minutes / 60)h \(minutes % 60)m" : "Late of \(minutes)m"
    }

    static func delayColor(_ delay: Int) -> Color { delay > 0 ? .red : .green }
}
