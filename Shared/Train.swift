import CoreData

nonisolated final class Train: StoredObject {
    var logo: String { get { read("logo") ?? "" } set { write("logo", newValue) } }
    var number: String { get { read("number") ?? "" } set { write("number", newValue) } }
    var identifier: String { get { read("identifier") ?? "" } set { write("identifier", newValue) } }
    var provider: String { get { read("provider") ?? "" } set { write("provider", newValue) } }

    var last_update_time: Date { get { read("last_update_time") ?? .distantPast } set { write("last_update_time", newValue) } }
    var delay: Int { get { read("delay") ?? 0 } set { write("delay", newValue) } }
    var direction: String { get { read("direction") ?? "" } set { write("direction", newValue) } }

    var issue: String { get { read("issue") ?? "" } set { write("issue", newValue) } }
    var calendarEventIdentifier: String? { get { read("calendarEventIdentifier") } set { write("calendarEventIdentifier", newValue) } }
    var sourceEmailTicketID: UUID? { get { read("sourceEmailTicketID") } set { write("sourceEmailTicketID", newValue) } }
    /// Shared by the trains saved together from one search result, so the list can
    /// fold them back into the journey they were picked as. Nil for a train on its own.
    var journeyID: UUID? { get { read("journeyID") } set { write("journeyID", newValue) } }

    /// The issue of a train that does not run, as Trenitalia words it.
    static let cancelledIssue = "Treno cancellato"
    var isCancelled: Bool { issue == Self.cancelledIssue }

    /// Set on a train of someone else while it is being added, until it is in its own file.
    var isJoining = false

    convenience init(id: UUID, logo: String, number: String, identifier: String, provider: String, last_update_time: Date, delay: Int, direction: String, issue: String, calendarEventIdentifier: String? = nil, sourceEmailTicketID: UUID? = nil, journeyID: UUID? = nil) {
        self.init(entity: Self.entity(), insertInto: nil)
        self.id = id
        self.logo = logo
        self.number = number
        self.identifier = identifier
        self.provider = provider
        self.last_update_time = last_update_time
        self.delay = delay
        self.direction = direction
        self.issue = issue
        self.calendarEventIdentifier = calendarEventIdentifier
        self.sourceEmailTicketID = sourceEmailTicketID
        self.journeyID = journeyID
    }
}

nonisolated struct StopSummary {
    // MARK: - Properties

    let first: Stop
    let last: Stop
    let firstNoIssues: Stop
    let lastNoIssues: Stop

    // MARK: - Methods

    static func calculate(for trainID: UUID, in allStops: [Stop]) -> StopSummary {
        calculate(in: allStops.filter { $0.id == trainID })
    }

    static func calculate(in trainStops: [Stop]) -> StopSummary {
        let sortedStops = trainStops.sorted(by: { $0.ref_time < $1.ref_time })
        let selectedStops = sortedStops.filter { $0.is_selected }
        let selectedNoIssues = selectedStops.filter { $0.status != 3 }
        
        let first = selectedStops.first ?? sortedStops.first ?? Stop.placeholder()
        let last = selectedStops.last ?? Stop.placeholder()
        let firstNoIssues = selectedNoIssues.first ?? selectedStops.first ?? sortedStops.first ?? Stop.placeholder()
        let lastNoIssues = selectedNoIssues.last ?? selectedStops.last ?? Stop.placeholder()
        
        return StopSummary(
            first: first,
            last: last,
            firstNoIssues: firstNoIssues,
            lastNoIssues: lastNoIssues
        )
    }
}
