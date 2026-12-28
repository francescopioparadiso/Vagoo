import Foundation
import CoreData
import WidgetKit

enum EmailTicketSyncService {
    @MainActor
    static func syncAccount(
        accountID: UUID,
        profile: UserProfile,
        viewContext: NSManagedObjectContext
    ) async throws {
        guard let emailIndex = profile.emails.firstIndex(where: { $0.id == accountID }) else { return }

        var updatedEmails = profile.emails
        let sampleIDs = Set(updatedEmails[emailIndex].content.filter(\.isSampleTicket).map(\.id))
        if !sampleIDs.isEmpty {
            updatedEmails[emailIndex].content.removeAll { $0.isSampleTicket }
            profile.emails = updatedEmails
            try deleteTrains(linkedTo: sampleIDs, viewContext: viewContext)
            try viewContext.save()
        }

        // Full scan only on first sync (or after a parser upgrade). A refresh
        // is incremental: it reads what arrived since `lastSyncedUID` and nothing else.
        let needsFullScan = updatedEmails[emailIndex].needsFullMailboxScan
        if needsFullScan {
            updatedEmails = profile.emails
            updatedEmails[emailIndex].lastSyncedUID = nil
            updatedEmails[emailIndex].pendingFailedUIDs = nil

            profile.emails = updatedEmails
            try viewContext.save()
        }

        let accountSnapshot = profile.emails[emailIndex]
        let fetchResult = try await EmailTrainFetcher(account: accountSnapshot).fetchEmails(
            afterUID: needsFullScan ? nil : accountSnapshot.lastSyncedUID,
            expectedUIDValidity: needsFullScan ? nil : accountSnapshot.imapUIDValidity,
            retryUIDs: needsFullScan ? [] : (accountSnapshot.pendingFailedUIDs ?? [])
        )
        try Task.checkCancellation()
        try saveFetchedEmails(
            fetchResult,
            emailIndex: emailIndex,
            profile: profile,
            viewContext: viewContext
        )
    }

    @MainActor
    private static func saveFetchedEmails(
        _ result: EmailFetchResult,
        emailIndex: Int,
        profile: UserProfile,
        viewContext: NSManagedObjectContext
    ) throws {
        var updatedEmails = profile.emails
        var updatedAccount = updatedEmails[emailIndex]

        if result.didResetUIDValidity {
            updatedAccount.content = []
        }

        for item in result.emails {
            if let index = updatedAccount.content.firstIndex(where: { $0.imapUID == item.imapUID && $0.leg == item.leg }) {
                applyParsedJourney(from: item, to: &updatedAccount.content[index])
            } else if let index = updatedAccount.content.firstIndex(where: {
                $0.leg == item.leg
                    && (CheckInLink.extractID(from: $0.link) == item.checkInID || $0.link == item.checkInID)
            }) {
                applyParsedJourney(from: item, to: &updatedAccount.content[index])
                // an Italo ticket keeps the email it was first read from: a forward of it
                // may have lost the barcode pictures
                if !updatedAccount.content[index].isItalo {
                    updatedAccount.content[index].imapUID = item.imapUID
                }
            } else {
                updatedAccount.content.append(emailContent(from: item))
            }
        }
        updatedAccount.lastSyncedUID = result.highestUID
        updatedAccount.pendingFailedUIDs = result.failedUIDs
        updatedAccount.syncGenerator = Emails.currentSyncGenerator
        if let uidValidity = result.uidValidity {
            updatedAccount.imapUIDValidity = uidValidity
        }

        updatedEmails[emailIndex] = updatedAccount
        profile.emails = updatedEmails
        try viewContext.save()
    }

    private static func emailContent(from item: FetchedEmail) -> EmailContent {
        EmailContent(
            imapUID: item.imapUID,
            date: item.date,
            link: item.checkInID,
            departureDate: item.departureDate,
            arrivalDate: item.arrivalDate,
            trainNumber: item.trainNumber,
            departureStation: item.departureStation,
            arrivalStation: item.arrivalStation,
            price: item.price,
            provider: item.provider,
            leg: item.leg
        )
    }

    private static func applyParsedJourney(from item: FetchedEmail, to ticket: inout EmailContent) {
        ticket.date = item.date
        ticket.link = item.checkInID
        ticket.provider = item.provider
        // Always restore timed departure/arrival from the email body when available.
        // Prefer email times over midnight-only values left by the check-in scraper.
        if let departureDate = item.departureDate,
           ticket.departureDate == nil || isMidnightOnly(ticket.departureDate) || !isMidnightOnly(departureDate) {
            ticket.departureDate = departureDate
        }
        if let arrivalDate = item.arrivalDate {
            ticket.arrivalDate = arrivalDate
        }
        if !item.trainNumber.isEmpty {
            ticket.trainNumber = item.trainNumber
        }
        if !item.departureStation.isEmpty {
            ticket.departureStation = item.departureStation
        }
        if !item.arrivalStation.isEmpty {
            ticket.arrivalStation = item.arrivalStation
        }
        if item.price != "Unknown" {
            ticket.price = item.price
        }
    }

    @MainActor
    static func fetchAndSaveTicketDetails(
        for ticketID: UUID,
        checkInID: String,
        emailIndex: Int,
        profile: UserProfile,
        viewContext: NSManagedObjectContext
    ) async throws {
        guard !checkInID.isEmpty else { return }

        guard profile.emails.indices.contains(emailIndex) else { return }
        let account = profile.emails[emailIndex]
        guard let ticketIndex = account.content.firstIndex(where: { $0.id == ticketID }) else { return }
              
        let uid = account.content[ticketIndex].imapUID

        // Italo: the journey is already in the ticket; its email adds the seat, the
        // barcode and the total.
        if account.content[ticketIndex].isItalo {
            let italo = try await EmailTrainFetcher(account: account)
                .fetchItaloDetails(forUID: uid, leg: account.content[ticketIndex].leg, emailDate: account.content[ticketIndex].date)
            try Task.checkCancellation()
            guard profile.emails.indices.contains(emailIndex),
                  let index = profile.emails[emailIndex].content.firstIndex(where: { $0.id == ticketID }) else { return }

            var updatedEmails = profile.emails
            updatedEmails[emailIndex].content[index].passengers = [
                EmailContentPassenger(name: italo.passengerName, carriage: italo.carriage, seat: italo.seat, qrcode: italo.barcode)
            ]
            if let price = italo.price { updatedEmails[emailIndex].content[index].price = price }
            updatedEmails[emailIndex].content[index].detailsFetchedAt = .now
            updatedEmails[emailIndex].content[index].detailsError = nil
            profile.emails = updatedEmails
            try viewContext.save()
            return
        }

        var fetchedDetails: EmailContent?
        
        // 1. Try extracting details from a PDF attachment if available
        let fetcher = EmailTrainFetcher(account: account)
        if let pdfs = try? await fetcher.fetchPDFs(forUID: uid),
           let firstPDF = pdfs.first {
            let passengers = PDFTicketParser.parse(pdfData: firstPDF)
            if !passengers.isEmpty && passengers.allSatisfy({ !$0.qrcode.isEmpty }) {
                fetchedDetails = account.content[ticketIndex]
                fetchedDetails?.passengers = passengers
                print("[PDFParser] Successfully extracted ticket details from PDF for \(uid)")
            }
        }
        
        // 2. Fallback to scraping the check-in web link
        if fetchedDetails == nil {
            print("[PDFParser] Falling back to check-in scraper for \(uid)")
            fetchedDetails = try await fetchTicketDetails(checkInID: checkInID)
        }
        
        guard let details = fetchedDetails else { return }
        try Task.checkCancellation()

        var updatedEmails = profile.emails
        updatedEmails[emailIndex].content[ticketIndex].link = checkInID
        if !details.trainNumber.isEmpty {
            updatedEmails[emailIndex].content[ticketIndex].trainNumber = details.trainNumber
        }
        if !details.departureStation.isEmpty {
            updatedEmails[emailIndex].content[ticketIndex].departureStation = details.departureStation
            updatedEmails[emailIndex].content[ticketIndex].arrivalStation = details.arrivalStation
        }
        updatedEmails[emailIndex].content[ticketIndex].passengers = details.passengers
        
        let currentDeparture = updatedEmails[emailIndex].content[ticketIndex].departureDate
        if currentDeparture == nil || isMidnightOnly(currentDeparture) {
            if let scraped = details.departureDate, !isMidnightOnly(scraped) || currentDeparture == nil {
                updatedEmails[emailIndex].content[ticketIndex].departureDate = scraped
            }
        }
        
        updatedEmails[emailIndex].content[ticketIndex].detailsFetchedAt = .now
        updatedEmails[emailIndex].content[ticketIndex].detailsError = nil
        profile.emails = updatedEmails
        try viewContext.save()
    }

    private static func isMidnightOnly(_ date: Date?) -> Bool {
        guard let date else { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return calendar.component(.hour, from: date) == 0
            && calendar.component(.minute, from: date) == 0
    }

    @MainActor
    private static func deleteTrains(linkedTo ticketIDs: Set<UUID>, viewContext: NSManagedObjectContext) throws {
        guard !ticketIDs.isEmpty else { return }
        let trains = try viewContext.all(Train.self)
        for train in trains where train.sourceEmailTicketID.map(ticketIDs.contains) == true {
            try viewContext.all(Stop.self, where: .stops(of: train.id)).forEach(viewContext.delete)
            try viewContext.all(Seat.self, where: .seats(of: train.id)).forEach(viewContext.delete)
            viewContext.delete(train)
        }
    }
}
