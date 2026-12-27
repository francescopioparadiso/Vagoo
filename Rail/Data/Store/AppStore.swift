import CoreData
import UIKit
import os

/// Opens the app's store and looks after it: a copy before Core Data's first run,
/// saving by itself, and keeping the trains of others apart.
///
/// Two files are open at once. `default.store` holds everything of this person's and
/// syncs with iCloud. `joined.store` holds only the trains they were invited to, and
/// stays on this device: whoever invited them owns those.
@MainActor
enum AppStore {
    // MARK: - Properties

    private static let joinedFileName = "joined.store"
    private static let backupFolderName = "Before Core Data"

    private static var observers: [NSObjectProtocol] = []
    private static var saving: Task<Void, Never>?

    // MARK: - Containers

    static func makeContainer() throws -> NSPersistentContainer {
        guard let databaseURL = SharedStore.databaseURL, let folderURL = SharedStore.folderURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        backUp(databaseURL, in: folderURL)

        // the same iCloud data SwiftData was syncing
        let own = NSPersistentStoreDescription(url: databaseURL)
        own.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: "iCloud.Rail")
        own.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        own.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)

        let joined = NSPersistentStoreDescription(url: folderURL.appendingPathComponent(joinedFileName))

        let container = NSPersistentCloudKitContainer(name: "Rail", managedObjectModel: SharedStore.model)
        try container.open([own, joined])
        lookAfter(container.viewContext)
        return container
    }

    /// An empty store that is gone with the process, for previews and screenshots.
    static func makeInMemoryContainer() -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "Rail", managedObjectModel: SharedStore.model)
        try! container.open([NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))])
        return container
    }

    /// Keeps the files as SwiftData left them, once, before Core Data opens them. On the
    /// same disk a copy takes no room until the original changes.
    private static func backUp(_ databaseURL: URL, in folderURL: URL) {
        let files = FileManager.default
        let backupURL = folderURL.appendingPathComponent(backupFolderName)
        guard files.fileExists(atPath: databaseURL.path), !files.fileExists(atPath: backupURL.path) else { return }

        do {
            // filled under another name, so one cut short is not taken for a whole one
            let partURL = folderURL.appendingPathComponent(backupFolderName + ".part")
            try? files.removeItem(at: partURL)
            try files.createDirectory(at: partURL, withIntermediateDirectories: true)
            for name in ["default.store", "default.store-wal", "default.store-shm", ".default_SUPPORT"] {
                let file = folderURL.appendingPathComponent(name)
                guard files.fileExists(atPath: file.path) else { continue }
                try files.copyItem(at: file, to: partURL.appendingPathComponent(name))
            }
            try files.moveItem(at: partURL, to: backupURL)
        } catch {
            SharedStore.logger.error("Failed to copy the store: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Main Context

    private static func lookAfter(_ context: NSManagedObjectContext) {
        context.automaticallyMergesChangesFromParent = true
        context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump

        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .NSManagedObjectContextObjectsDidChange, object: context, queue: nil) { note in
                MainActor.assumeIsolated {
                    // what iCloud changed underneath a view has to redraw it
                    for key in [NSRefreshedObjectsKey, NSInvalidatedObjectsKey] {
                        (note.userInfo?[key] as? Set<NSManagedObject>)?.forEach { ($0 as? StoredObject)?.announceChange() }
                    }
                    saveSoon(context)
                }
            },
            center.addObserver(forName: .NSManagedObjectContextWillSave, object: context, queue: nil) { _ in
                MainActor.assumeIsolated { sortIntoStores(context) }
            },
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { save(context) }
            }
        ]
    }

    /// Saves a moment after a change, once for all the changes of that moment.
    private static func saveSoon(_ context: NSManagedObjectContext) {
        guard context.hasChanges, saving == nil else { return }
        saving = Task {
            try? await Task.sleep(for: .seconds(1))
            saving = nil
            save(context)
        }
    }

    private static func save(_ context: NSManagedObjectContext) {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            SharedStore.logger.error("Failed to save: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Puts each new object in its file: a joined train with its stops in the one kept
    /// on this device, anything else in this person's own.
    private static func sortIntoStores(_ context: NSManagedObjectContext) {
        guard let stores = context.persistentStoreCoordinator?.persistentStores,
              let own = stores.first(where: { $0.url?.lastPathComponent == SharedStore.databaseFileName }),
              let joined = stores.first(where: \.isJoined) else { return }

        let added = context.insertedObjects
        guard !added.isEmpty else { return }
        let joinedTrains = Set(((try? context.all(Train.self)) ?? []).filter(\.isJoined).map(\.id))

        for object in added {
            let trainID = (object as? Seat)?.trainID ?? (object as? StoredObject)?.id
            let belongsToOthers = trainID.map(joinedTrains.contains) ?? false
            context.assign(object, to: belongsToOthers ? joined : own)
        }
    }
}

extension Train {
    /// Whether this is someone else's train, which this person was only invited to follow.
    nonisolated var isJoined: Bool { isJoining || objectID.persistentStore?.isJoined == true }
}

extension NSPersistentStore {
    /// Whether this is the file of the trains this person was invited to.
    nonisolated var isJoined: Bool { url?.lastPathComponent == "joined.store" }
}
