import Foundation
import CoreData
import WidgetKit

enum EmailPassSyncService {
    /// Reads the linked mailboxes for the passes that arrived since the last time and
    /// adds each one that is not in the app yet, newest first.
    @MainActor
    static func importNewPasses(profile: UserProfile, viewContext: NSManagedObjectContext) async {
        await forEachMailbox(of: profile) { accountID in
            // a mailbox that fails now may still have passes left from the last sync
            try? await syncAccount(accountID: accountID, profile: profile, viewContext: viewContext)
            await addPasses(accountID: accountID, profile: profile, viewContext: viewContext)
        }
    }

    @MainActor
    static func addPasses(accountID: UUID, profile: UserProfile, viewContext: NSManagedObjectContext) async {
        guard let account = profile.emails.first(where: { $0.id == accountID }) else { return }

        for emailPass in account.passes.sorted(by: { $0.startDate > $1.startDate })
        where !emailPass.qrcode.isEmpty && !account.addedKeys.contains(emailPass.fingerprint) {
            if !isStored(emailPass, viewContext: viewContext) {
                let withPDF = await withStagedPDF(emailPass, account: account)
                // the sheet can be closed, and another mailbox can bring the same pass, meanwhile
                guard !Task.isCancelled else { return }
                let stored = (try? viewContext.all(Pass.self)) ?? []
                savePass(withPDF, viewContext: viewContext, existingPasses: stored)
            }
            profile.markAdded(emailPass.fingerprint, accountID: accountID)
        }
    }

    /// Whether the app already has the pass: same name, same days.
    @MainActor
    private static func isStored(_ emailPass: EmailPassContent, viewContext: NSManagedObjectContext) -> Bool {
        let stored = (try? viewContext.all(Pass.self)) ?? []
        return stored.contains {
            Calendar.current.isDate($0.start_date, inSameDayAs: emailPass.startDate)
                && Calendar.current.isDate($0.expiry_date, inSameDayAs: emailPass.endDate)
                && $0.name.caseInsensitiveCompare(emailPass.name) == .orderedSame
        }
    }

    @MainActor
    static func syncAccount(
        accountID: UUID,
        profile: UserProfile,
        viewContext: NSManagedObjectContext
    ) async throws {
        guard let emailIndex = profile.emails.firstIndex(where: { $0.id == accountID }) else { return }

        var updatedEmails = profile.emails
        let needsFullScan = updatedEmails[emailIndex].needsFullPassMailboxScan
        if needsFullScan {
            updatedEmails[emailIndex].lastSyncedPassUID = nil
            updatedEmails[emailIndex].pendingFailedPassUIDs = nil
            // the rescan stages every PDF afresh, so the old copies would only linger
            updatedEmails[emailIndex].passes.forEach { PassPDFStore.discard($0.pdfFilename) }
            updatedEmails[emailIndex].passes = []
            profile.emails = updatedEmails
            try viewContext.save()
        }

        let accountSnapshot = profile.emails[emailIndex]
        let fetchResult = try await EmailPassFetcher(account: accountSnapshot).fetchPassEmails(
            afterUID: needsFullScan ? nil : accountSnapshot.lastSyncedPassUID,
            expectedUIDValidity: needsFullScan ? nil : accountSnapshot.passImapUIDValidity,
            retryUIDs: needsFullScan ? [] : (accountSnapshot.pendingFailedPassUIDs ?? [])
        )
        try Task.checkCancellation()
        try saveFetchedPasses(
            fetchResult,
            emailIndex: emailIndex,
            profile: profile,
            viewContext: viewContext
        )
    }

    /// The pass with its PDF staged on this device, downloading the email again when
    /// the staged copy is missing — already moved onto an imported pass, or staged on
    /// another device before the list synced here. Unchanged if that fails.
    @MainActor
    static func withStagedPDF(_ emailPass: EmailPassContent, account: Emails) async -> EmailPassContent {
        guard !PassPDFStore.exists(emailPass.pdfFilename) else { return emailPass }
        do {
            guard let pdf = try await EmailPassFetcher(account: account).fetchPDF(
                uid: emailPass.imapUID,
                name: emailPass.name,
                startDate: emailPass.startDate,
                endDate: emailPass.endDate
            ), let filename = PassPDFStore.stage(pdf) else { return emailPass }
            var staged = emailPass
            staged.pdfFilename = filename
            return staged
        } catch {
            print("Error downloading pass PDF: \(error)")
            return emailPass
        }
    }

    @MainActor
    @discardableResult
    static func savePass(
        _ emailPass: EmailPassContent,
        viewContext: NSManagedObjectContext,
        existingPasses: [Pass]
    ) -> Pass? {
        let fingerprintStart = Calendar.current.startOfDay(for: emailPass.startDate)
        let fingerprintEnd = Calendar.current.startOfDay(for: emailPass.endDate)

        // If a previous import saved a default/incorrect start date for the same pass,
        // update that record instead of inserting a duplicate.
        if let existingIndex = existingPasses.firstIndex(where: {
            Calendar.current.isDate($0.expiry_date, inSameDayAs: fingerprintEnd)
                && $0.name.caseInsensitiveCompare(emailPass.name) == .orderedSame
        }) {
            let pass = existingPasses[existingIndex]
            pass.start_date = emailPass.startDate
            pass.expiry_date = emailPass.endDate
            pass.name = emailPass.name
            pass.price = emailPass.price
            pass.image = emailPass.qrcode.isEmpty ? pass.image : emailPass.qrcode
            if let pdf = PassPDFStore.load(emailPass.pdfFilename) {
                pass.pdf = pdf
                PassPDFStore.discard(emailPass.pdfFilename)
            }
            try? viewContext.save()
            WidgetCenter.shared.reloadAllTimelines()
            return pass
        }

        // Already stored under the same period: top up anything the earlier
        // import couldn't parse rather than walking away or duplicating.
        if let stored = existingPasses.first(where: {
            Calendar.current.isDate($0.start_date, inSameDayAs: fingerprintStart)
                && Calendar.current.isDate($0.expiry_date, inSameDayAs: fingerprintEnd)
        }) {
            fillInMissingDetails(of: stored, from: emailPass, viewContext: viewContext)
            return stored
        }

        let pass = Pass(
            id: UUID(),
            name: emailPass.name,
            start_date: emailPass.startDate,
            expiry_date: emailPass.endDate,
            is_principal: false,
            price: emailPass.price,
            image: emailPass.qrcode.isEmpty ? nil : emailPass.qrcode,
            pdf: PassPDFStore.load(emailPass.pdfFilename)
        )
        viewContext.insert(pass)
        PassPDFStore.discard(emailPass.pdfFilename)
        try? viewContext.save()
        WidgetCenter.shared.reloadAllTimelines()
        return pass
    }

    /// Backfills a stored pass when a later sync parses something the first one
    /// missed — a price the old regex couldn't read, or a PDF added since.
    static func fillInMissingDetails(
        of pass: Pass,
        from emailPass: EmailPassContent,
        viewContext: NSManagedObjectContext
    ) {
        var changed = false

        let parsedPrice = emailPass.price.trimmingCharacters(in: .whitespaces)
        let storedPrice = pass.price.trimmingCharacters(in: .whitespaces)
        if !parsedPrice.isEmpty, parsedPrice.lowercased() != "unknown", storedPrice != parsedPrice {
            pass.price = parsedPrice
            changed = true
        }

        if (pass.pdf?.isEmpty ?? true), let pdf = PassPDFStore.load(emailPass.pdfFilename) {
            pass.pdf = pdf
            PassPDFStore.discard(emailPass.pdfFilename)
            changed = true
        }

        if (pass.image?.isEmpty ?? true), !emailPass.qrcode.isEmpty {
            pass.image = emailPass.qrcode
            changed = true
        }

        if changed {
            try? viewContext.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    @MainActor
    private static func saveFetchedPasses(
        _ fetchResult: EmailPassFetchResult,
        emailIndex: Int,
        profile: UserProfile,
        viewContext: NSManagedObjectContext
    ) throws {
        var updatedEmails = profile.emails
        var passes = updatedEmails[emailIndex].passes

        for fetched in fetchResult.passes {
            let content = EmailPassContent(
                imapUID: fetched.imapUID,
                date: fetched.date,
                name: fetched.name,
                startDate: fetched.startDate,
                endDate: fetched.endDate,
                price: fetched.price,
                qrcode: fetched.qrcode,
                pdfFilename: fetched.pdfFilename
            )
            if let index = passes.firstIndex(where: {
                $0.imapUID == content.imapUID || $0.fingerprint == content.fingerprint
            }) {
                var replacement = content
                if replacement.pdfFilename == nil {
                    // a re-scan that didn't re-extract the PDF must not drop the
                    // one already staged, or the pass loses its document
                    replacement.pdfFilename = passes[index].pdfFilename
                } else if passes[index].pdfFilename != replacement.pdfFilename {
                    PassPDFStore.discard(passes[index].pdfFilename)
                }
                passes[index] = replacement
            } else {
                passes.append(content)
            }
        }

        updatedEmails[emailIndex].passes = passes
        if let highest = fetchResult.highestUID {
            updatedEmails[emailIndex].lastSyncedPassUID = highest
        }
        if let validity = fetchResult.uidValidity {
            updatedEmails[emailIndex].passImapUIDValidity = validity
        }
        updatedEmails[emailIndex].pendingFailedPassUIDs =
            fetchResult.failedUIDs.isEmpty ? nil : fetchResult.failedUIDs
        updatedEmails[emailIndex].passSyncGenerator = Emails.currentPassSyncGenerator
        profile.emails = updatedEmails
        try viewContext.save()

        // Passes imported before the parser could read their price (or before
        // PDFs were stored) are refreshed here, so a sync is enough — the user
        // shouldn't have to delete and re-add them.
        let stored = (try? viewContext.all(Pass.self)) ?? []
        guard !stored.isEmpty else { return }
        for content in passes {
            let start = Calendar.current.startOfDay(for: content.startDate)
            let end = Calendar.current.startOfDay(for: content.endDate)
            guard let match = stored.first(where: {
                Calendar.current.isDate($0.start_date, inSameDayAs: start)
                    && Calendar.current.isDate($0.expiry_date, inSameDayAs: end)
            }) else { continue }
            fillInMissingDetails(of: match, from: content, viewContext: viewContext)
        }
    }
}
