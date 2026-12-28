import CloudKit
import CoreData
import UIKit
import os

/// Lets others follow a journey in their own Today list.
///
/// The train goes to iCloud as one `Journey` record, in a zone of its own next to the
/// app's data, shared with the people invited and nobody else. They join by opening the
/// share's link, which iCloud opens for them alone. The app can't do it for them: iCloud
/// never tells who an invited person is until they are in.
///
/// Those invited keep the train in a file of its own (see `AppStore`) and follow it
/// from the railways' own data, as with any train. No seats or codes are ever sent.
@MainActor
final class JourneySharing {
    static let shared = JourneySharing()

    // MARK: - Properties

    private static let logger = Logger(subsystem: "com.francescoparadis.Rail", category: "JourneySharing")
    private static let zoneName = "Journeys"
    /// The app's own icon, for the invitation's preview.
    static let appIcon = UIImage(named: "AppIcon60x60")

    /// Made when first needed: a screenshot run never touches iCloud.
    private lazy var cloud = CKContainer(identifier: "iCloud.Rail")
    private let zoneID = CKRecordZone.ID(zoneName: zoneName)

    private var context: NSManagedObjectContext?
    private var isSyncing = false
    private var needsSync = false

    /// Journeys deleted or left here that iCloud may not know about yet.
    @Kept("endedJourneys") private var ended: Set<String>
    @Kept("leftJourneys") private var left: Set<String>
    @Kept("journeySubscriptions") private var subscribed: Set<String>

    // MARK: - Owner

    /// The people a train is shared with, or nil when it is shared with nobody.
    func share(of trainID: UUID) async throws -> CKShare? {
        guard let reference = try await record(recordID(trainID))?.share else { return nil }
        return try await record(reference.recordID) as? CKShare
    }

    /// One of this person's own records, or nil when there is none.
    private func record(_ id: CKRecord.ID) async throws -> CKRecord? {
        do {
            return try await cloud.privateCloudDatabase.record(for: id)
        } catch let error as CKError where Self.isMissing(error) {
            return nil
        }
    }

    /// Adds someone by the email or phone number of their iCloud account.
    func invite(_ address: String, to train: Train, stops: [Stop]) async throws -> CKShare {
        let person: CKShare.Participant
        do {
            person = try await retrying {
                address.contains("@")
                    ? try await cloud.shareParticipant(forEmailAddress: address)
                    : try await cloud.shareParticipant(forPhoneNumber: address)
            }
        } catch {
            throw SharingError(error, address: address)
        }
        person.permission = .readOnly

        do {
            let database = cloud.privateCloudDatabase
            _ = try await retrying { try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: []) }

            let journeyID = recordID(train.id)
            let journey = try await retrying { try await record(journeyID) } ?? CKRecord(recordType: "Journey", recordID: journeyID)
            let payload = TrainSharing.payload(train: train, stops: stops)
            journey["train"] = TrainSharing.url(for: payload)?.absoluteString
            journey["until"] = Self.end(of: payload)

            let share: CKShare
            if let reference = journey.share, let existing = try await database.record(for: reference.recordID) as? CKShare {
                share = existing
            } else {
                share = Self.newShare(of: journey)
            }
            if !share.participants.contains(person) { share.addParticipant(person) }

            let result = try await retrying {
                try await database.modifyRecords(saving: [journey, share], deleting: [], savePolicy: .ifServerRecordUnchanged)
            }
            guard let saved = try result.saveResults[share.recordID]?.get() as? CKShare else { throw CKError(.internalError) }
            return saved
        } catch {
            throw SharingError(error)
        }
    }

    private static func newShare(of journey: CKRecord) -> CKShare {
        let share = CKShare(rootRecord: journey)
        share.publicPermission = .none
        // what iCloud calls the invitation wherever its link is shown
        share[CKShare.SystemFieldKey.title] = "Vagoo"
        share[CKShare.SystemFieldKey.thumbnailImageData] = appIcon?.pngData()
        return share
    }

    func remove(_ person: CKShare.Participant, from share: CKShare, trainID: UUID) async throws -> CKShare? {
        // the last one out ends the sharing
        guard share.participants.filter({ $0.role != .owner }).count > 1 else {
            try await deleteJourney(trainID)
            return nil
        }
        do {
            share.removeParticipant(person)
            let result = try await retrying {
                try await cloud.privateCloudDatabase.modifyRecords(saving: [share], deleting: [], savePolicy: .ifServerRecordUnchanged)
            }
            return try result.saveResults[share.recordID]?.get() as? CKShare
        } catch {
            throw SharingError(error)
        }
    }

    /// Takes a deleted train away from the people who were following it.
    func end(_ trainID: UUID) {
        ended.insert(trainID.uuidString)
        sync()
    }

    private func deleteJourney(_ trainID: UUID) async throws {
        do {
            _ = try await cloud.privateCloudDatabase.deleteRecord(withID: recordID(trainID))
        } catch let error as CKError where Self.isMissing(error) {
            // it was never shared, or is already gone
        } catch {
            throw SharingError(error)
        }
    }

    // MARK: - Invited

    /// Stops following someone's train.
    func leave(_ trainID: UUID) {
        left.insert(trainID.uuidString)
        sync()
    }

    /// Joins from the link.
    func accept(_ metadata: CKShare.Metadata) async {
        do {
            _ = try await retrying { try await cloud.accept(metadata) }
            // invited again after leaving it
            if let trainID = metadata.hierarchicalRootRecordID?.recordName { left.remove(trainID) }
        } catch {
            Self.logger.error("Failed to join: \(error.localizedDescription, privacy: .public)")
        }
        await syncNow()
    }

    // MARK: - Sync

    /// Starts following the changes: call once the store is open.
    func start(in context: NSManagedObjectContext) {
        guard !ScreenshotMode.isActive else { return }
        self.context = context
        sync()
    }

    func sync() {
        Task { await syncNow() }
    }

    /// Brings the trains this person follows up to date.
    func syncNow() async {
        guard let context else { return }
        guard !isSyncing else { needsSync = true; return }
        isSyncing = true
        defer { isSyncing = false }

        repeat {
            needsSync = false
            removePastJourneys(in: context)
            do {
                guard try await cloud.accountStatus() == .available else { return }
                await subscribe(try await cloud.userRecordID())
                await finishDeletions()
                try await updateJoinedTrains(in: context)
            } catch {
                Self.logger.error("Failed to sync: \(error.localizedDescription, privacy: .public)")
            }
        } while needsSync
    }

    /// Reads every journey shared with this person, adds the new ones and drops those
    /// taken back.
    private func updateJoinedTrains(in context: NSManagedObjectContext) async throws {
        let database = cloud.sharedCloudDatabase
        var journeys: [String: TrainSharing.Payload] = [:]
        for zone in try await database.allRecordZones() where zone.zoneID.zoneName == Self.zoneName {
            for record in try await records(in: zone.zoneID, of: database) where record.recordType == "Journey" {
                let name = record.recordID.recordName
                if left.contains(name) {
                    // leaving is taking oneself out of the share
                    if let share = record.share { _ = try? await database.deleteRecord(withID: share.recordID) }
                    continue
                }
                guard let url = (record["train"] as? String).flatMap(URL.init(string:)),
                      let payload = TrainSharing.payload(from: url) else { continue }
                journeys[name] = payload
            }
        }

        let joined = try context.all(Train.self).filter(\.isJoined)
        for train in joined where journeys[train.id.uuidString] == nil {
            delete(train, in: context)
        }
        for (name, payload) in journeys {
            guard let id = UUID(uuidString: name), !Self.isPast(Self.end(of: payload)),
                  !joined.contains(where: { $0.id == id }) else { continue }
            TrainSharing.insert(payload, id: id, isJoining: true, into: context)
        }
        if context.hasChanges { try context.save() }
    }

    /// A joined train is gone when its day is.
    private func removePastJourneys(in context: NSManagedObjectContext) {
        guard let trains = try? context.all(Train.self) else { return }
        for train in trains where train.isJoined {
            let stops = (try? context.all(Stop.self, where: .stops(of: train.id))) ?? []
            if Self.isPast(StopSummary.calculate(in: stops).last.arr_time_eff) { delete(train, in: context) }
        }
        if context.hasChanges { try? context.save() }
    }

    private func delete(_ train: Train, in context: NSManagedObjectContext) {
        ((try? context.all(Stop.self, where: .stops(of: train.id))) ?? []).forEach(context.delete)
        context.delete(train)
    }

    /// Ends what was deleted here, and clears this person's own journeys once over. A day
    /// later than for those following, who may still be on a late train past midnight.
    private func finishDeletions() async {
        for name in ended {
            guard let id = UUID(uuidString: name), (try? await deleteJourney(id)) != nil else { continue }
            ended.remove(name)
        }

        let yesterday = Date().addingTimeInterval(-86_400)
        guard let records = try? await records(in: zoneID, of: cloud.privateCloudDatabase) else { return }
        for record in records where record.recordType == "Journey" {
            guard let until = record["until"] as? Date, Self.isPast(until, now: yesterday) else { continue }
            if let id = UUID(uuidString: record.recordID.recordName) { try? await deleteJourney(id) }
        }
    }

    private func records(in zone: CKRecordZone.ID, of database: CKDatabase) async throws -> [CKRecord] {
        var records: [CKRecord] = []
        var token: CKServerChangeToken?
        var hasMore = true
        while hasMore {
            let page = try await retrying { try await database.recordZoneChanges(inZoneWith: zone, since: token) }
            records += page.modificationResultsByID.values.compactMap { try? $0.get().record }
            token = page.changeToken
            hasMore = page.moreComing
        }
        return records
    }

    /// Asks iCloud to wake the app when a joined train changes.
    private func subscribe(_ user: CKRecord.ID) async {
        guard !subscribed.contains(user.recordName) else { return }

        let silent = CKSubscription.NotificationInfo()
        silent.shouldSendContentAvailable = true

        let journeys = CKDatabaseSubscription(subscriptionID: "journeys")
        journeys.notificationInfo = silent

        do {
            _ = try await cloud.sharedCloudDatabase.save(journeys)
            subscribed = [user.recordName]
        } catch {
            Self.logger.error("Failed to subscribe: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Helpers

    private func recordID(_ trainID: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: trainID.uuidString, zoneID: zoneID)
    }

    /// When the passenger gets off.
    private static func end(of payload: TrainSharing.Payload) -> Date {
        (payload.stops.last(where: \.selected) ?? payload.stops.last)?.time ?? .distantPast
    }

    private static func isPast(_ date: Date, now: Date = Date()) -> Bool {
        date < Calendar.current.startOfDay(for: now)
    }

    private static func isMissing(_ error: CKError) -> Bool {
        [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code)
    }

    /// A call to iCloud, up to three times while it is unreachable or busy.
    private func retrying<Value>(_ call: () async throws -> Value) async throws -> Value {
        var attempt = 1
        while true {
            do {
                return try await call()
            } catch let error as CKError where attempt < 3 && SharingError.isTemporary(error) {
                try await Task.sleep(for: .seconds(error.retryAfterSeconds ?? Double(attempt)))
                attempt += 1
            }
        }
    }
}

/// What went wrong, in words the person can act on.
struct SharingError: LocalizedError {
    let errorDescription: String?

    init(_ error: Error, address: String? = nil) {
        if let error = error as? SharingError {
            self = error
            return
        }
        errorDescription = switch error as? CKError {
        case let error? where Self.isTemporary(error):
            String(localized: "iCloud can't be reached right now. Check the connection and try again.")
        case let error? where error.code == .notAuthenticated:
            String(localized: "Sign in to iCloud in Settings to invite people.")
        default:
            address.map { String(localized: "No iCloud account was found for \($0).") } ?? error.localizedDescription
        }
    }

    static func isTemporary(_ error: CKError) -> Bool {
        [.networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy].contains(error.code)
    }
}

/// A set of names remembered between launches.
@propertyWrapper
private struct Kept {
    private let key: String

    init(_ key: String) { self.key = key }

    var wrappedValue: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        nonmutating set { UserDefaults.standard.set(Array(newValue), forKey: key) }
    }
}
