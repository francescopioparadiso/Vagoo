import Foundation
import PDFKit

/// Buying a train's ticket on its railway's own website: the page to open, and what the
/// website says once the ticket is paid.
enum TicketPurchase {
    /// A traveller of a bought ticket. The id is the one Trenitalia names their code by.
    struct Traveller {
        var id = ""
        var passenger: EmailContentPassenger
    }

    private static let rome = TimeZone(identifier: "Europe/Rome") ?? .current
    private static var language: String { Locale.current.language.languageCode?.identifier == "it" ? "it" : "en" }

    // MARK: - The page to open

    /// The website with the journey already searched, or its first page when it does not
    /// know one of the stations.
    static func url(provider: String, from: String, to: String, departure: Date) async -> URL {
        provider == "italo"
            ? italoURL(from: from, to: to, departure: departure)
            : await trenitaliaURL(from: from, to: to, departure: departure)
    }

    private static func italoURL(from: String, to: String, departure: Date) -> URL {
        let home = URL(string: "https://biglietti.italotreno.com/\(language)/booking/ricerca-treni")!
        guard let from = ItaloAPI.station(emailName: from), let to = ItaloAPI.station(emailName: to) else { return home }
        return home.appending(queryItems: [
            URLQueryItem(name: "osc", value: from.code),
            URLQueryItem(name: "dsc", value: to.code),
            URLQueryItem(name: "od", value: format(departure, "yyyy-MM-dd")),
            URLQueryItem(name: "adt", value: "1"),
            URLQueryItem(name: "startSearch", value: "true")
        ])
    }

    private static func trenitaliaURL(from: String, to: String, departure: Date) async -> URL {
        let home = "https://www.lefrecce.it/Channels.Website.WEB/"
        async let origin = trenitaliaName(of: from)
        async let destination = trenitaliaName(of: to)
        guard let origin = await origin, let destination = await destination else { return URL(string: home)! }

        var query = URLComponents()
        query.queryItems = [
            URLQueryItem(name: "action", value: "searchTickets"),
            URLQueryItem(name: "lang", value: language),
            URLQueryItem(name: "departureStation", value: origin),
            URLQueryItem(name: "arrivalStation", value: destination),
            URLQueryItem(name: "departureDate", value: format(departure, "dd-MM-yyyy")),
            URLQueryItem(name: "departureTime", value: format(departure, "HH")),
            URLQueryItem(name: "noOfAdults", value: "1"),
            URLQueryItem(name: "noOfChildren", value: "0"),
            URLQueryItem(name: "selectedTrainType", value: "tutti")
        ]
        return URL(string: home + "#/handoff?" + (query.percentEncodedQuery ?? "")) ?? URL(string: home)!
    }

    /// The website finds a station only by a name close to its own, while the live feed
    /// shortens them: "Torino P.Nuova", "Firenze S.M.N.".
    private static func trenitaliaName(of station: String) async -> String? {
        let names = [station] + StationLookup.names(of: station)
        for name in names + names.map(spelledOut) {
            if let found = await TrenitaliaAPI().stationAutocomplete(name: name).first { return found.name }
        }
        return nil
    }

    static func spelledOut(_ name: String) -> String {
        var name = name.lowercased()
        for (short, long) in [
            ("/av", ""), ("av mediopadana", "av"), ("s.m.n.", "s. m. novella"), ("santa maria novella", "s. m. novella"),
            ("s.m.novella", "s. m. novella"), ("c.le", "centrale"), ("p.ta ", "porta "),
            ("p.principe", "piazza principe"), ("p. principe", "piazza principe"),
            ("campo marte", "campo di marte"), ("c.marte", "campo di marte"), ("rho fiera", "rho-fiera"),
            ("reggio calabria", "reggio di calabria"), ("/bozen", " bozen"),
            ("p. ", "porta "), ("p.", "porta "), ("s.lucia", "s. lucia"), ("santa lucia", "s. lucia")
        ] {
            name = name.replacingOccurrences(of: short, with: long)
        }
        return name
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = rome
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    // MARK: - What was bought

    /// Whether Trenitalia's last page is about a paid ticket: it also opens for one that
    /// could not be issued, and for a seat only held.
    static func isTrenitaliaPaid(_ purchase: [String: Any]) -> Bool {
        let type = (purchase["header"] as? [String: Any])?["type"] as? String ?? ""
        return purchase["bookingFinalized"] as? Bool != false
            && purchase["status"] as? String != "NOT_FINALIZED"
            && !type.contains("POSTO_CLICK")
    }

    /// The ids of the journeys bought, to ask Trenitalia for their codes.
    static func trenitaliaJourneyIDs(in purchase: [String: Any]) -> [String] {
        let summary = purchase["purchaseSummaryContainerView"] as? [String: Any]
        return (summary?["solutions"] as? [[String: Any]] ?? []).compactMap { text($0["resourceId"]) }
    }

    /// Who travels on this train: a purchase can hold its return, or a change, as well.
    static func trenitaliaTravellers(in purchase: Any, number: String, departure: Date) -> [Traveller] {
        if let list = purchase as? [Any] {
            return list.flatMap { trenitaliaTravellers(in: $0, number: number, departure: departure) }
        }
        guard let node = purchase as? [String: Any] else { return [] }
        guard let view = node["nodeView"] as? [String: Any],
              let offers = node["offerContainerSummaryViews"] as? [[String: Any]] else {
            return node.values.flatMap { trenitaliaTravellers(in: $0, number: number, departure: departure) }
        }

        let train = view["train"] as? [String: Any] ?? [:]
        guard isSame(number, train["description"], train["name"]), isSameDay(departure, view["departureTime"]) else { return [] }
        return offers.flatMap { $0["offerSummaryViews"] as? [[String: Any]] ?? [] }.map { offer in
            let traveller = offer["traveller"] as? [String: Any] ?? [:]
            let place = (offer["seatInfo"] as? [[String: Any]])?.first ?? [:]
            return Traveller(id: text(offer["resourceId"]) ?? "", passenger: passenger(
                first: traveller["firstName"], last: traveller["lastName"], carriage: place["wagon"], seat: place["seat"]
            ))
        }
    }

    /// Who travels on this train by Italo's purchase, with what its Wallet pass is asked by.
    static func italoTravellers(in purchase: [String: Any], number: String, departure: Date) -> [(traveller: Traveller, pass: [String: String])] {
        let ticket = purchase["ticket"] as? [String: Any] ?? [:]
        let journeys = ticket["journeys"] as? [[String: Any]] ?? []
        return journeys.flatMap { journey in
            let people = (ticket["passengers"] ?? journey["passengers"]) as? [[String: Any]] ?? []
            return (journey["segments"] as? [[String: Any]] ?? [])
                .filter { isSame(number, $0["trainNumber"]) && isSameDay(departure, $0["std"]) }
                .flatMap { segment in
                    (segment["paxSeats"] as? [[String: Any]] ?? []).map { place in
                        let person = people.first { text($0["passengerNumber"]) == text(place["passengerNumber"]) } ?? [:]
                        return (
                            Traveller(passenger: passenger(
                                first: person["firstName"], last: person["lastName"], carriage: place["compartment"], seat: place["seat"]
                            )),
                            [
                                "departureStationCode": text(segment["departureStation"]) ?? "",
                                "arrivalStationCode": text(segment["arrivalStation"]) ?? "",
                                "passengerName": text(person["firstName"]) ?? "",
                                "passengerSurname": text(person["lastName"]) ?? ""
                            ]
                        )
                    }
                }
        }
    }

    /// The code of a traveller in the ticket's PDF, which has a page for each of them and
    /// each train.
    static func code(for passenger: EmailContentPassenger, isOnlyOne: Bool, number: String, inPDF data: Data) -> Data? {
        guard let document = PDFDocument(data: data) else { return nil }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), document.pageCount == 1 || page.string?.contains(number) == true else { continue }
            let single = PDFDocument()
            single.insert(page.copy() as? PDFPage ?? page, at: 0)
            guard let found = single.dataRepresentation().map({ PDFTicketParser.parse(pdfData: $0) })?.first, !found.qrcode.isEmpty else { continue }
            if isOnlyOne || (found.carriage == passenger.carriage && found.seat == passenger.seat) { return found.qrcode }
        }
        return nil
    }

    // MARK: - Reading values

    private static func passenger(first: Any?, last: Any?, carriage: Any?, seat: Any?) -> EmailContentPassenger {
        EmailContentPassenger(
            name: [first, last].compactMap { text($0) }.joined(separator: " ").capitalized,
            carriage: Int(text(carriage) ?? "") ?? 0,
            seat: text(seat) ?? "",
            qrcode: Data()
        )
    }

    /// The websites send some numbers as text and some as they are.
    private static func text(_ value: Any?) -> String? {
        if let text = value as? String { return text.trimmingCharacters(in: .whitespaces) }
        return (value as? NSNumber)?.stringValue
    }

    private static func isSame(_ number: String, _ values: Any?...) -> Bool {
        let digits = number.filter(\.isNumber)
        return !digits.isEmpty && values.contains { text($0)?.filter(\.isNumber) == digits }
    }

    /// Both websites send the times of a train as "2026-12-25T10:00:00", in Italy's time.
    private static func isSameDay(_ departure: Date, _ time: Any?) -> Bool {
        guard let time = text(time), time.count >= 10 else { return true }
        return time.hasPrefix(format(departure, "yyyy-MM-dd"))
    }
}
