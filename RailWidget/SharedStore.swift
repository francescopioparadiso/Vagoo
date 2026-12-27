import CoreData
import Observation
import os

// The app's Core Data store, shared with the widget through the app group.
//
// Up to version 2.5 the same file was written by SwiftData. Core Data opens it in
// place: `model` describes the very same tables SwiftData made, so nothing is copied
// or converted, and iCloud keeps syncing with devices still on the older version.
// Changing an entity here means migrating everyone's data: only ever add to it.

nonisolated enum SharedStore {
    // MARK: - Properties

    static let appGroupID = "group.com.francescoparadis.Rail"
    static let databaseFileName = "default.store"
    static let logger = Logger(subsystem: "com.francescoparadis.Rail", category: "SharedStore")

    static var folderURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static var databaseURL: URL? { folderURL?.appendingPathComponent(databaseFileName) }

    /// One model for the whole process: two would both claim the same classes.
    static let model: NSManagedObjectModel = {
        let model = NSManagedObjectModel()
        model.versionIdentifiers = ["1.0.0"]
        model.entities = [
            entity(Train.self, [
                text("logo"), text("number"), text("identifier"), text("provider"), text("direction"), text("issue"),
                date("last_update_time"), integer("delay"),
                attribute("calendarEventIdentifier", .string), attribute("sourceEmailTicketID", .uuid), attribute("journeyID", .uuid)
            ]),
            entity(Stop.self, [
                text("name"), text("platform"), text("weather"),
                flag("is_selected"), flag("is_completed"), flag("is_in_station"),
                integer("status"), integer("dep_delay"), integer("arr_delay"),
                date("dep_time_id"), date("arr_time_id"), date("dep_time_eff"), date("arr_time_eff"), date("ref_time")
            ]),
            entity(Seat.self, [
                attribute("trainID", .uuid, default: UUID()), text("name"), text("carriage"), text("number"), file("image")
            ]),
            entity(Favorite.self, [
                integer("index"), text("identifier"), text("provider"), text("logo"), text("number"),
                list("stop_names"), list("stop_ref_times")
            ]),
            entity(Pass.self, [
                text("name"), date("start_date"), date("expiry_date"), flag("is_principal"), text("price"), file("image"), file("pdf")
            ]),
            entity(UserProfile.self, [
                text("name"), file("photo"), CalendarSettings.attribute, NotificationSettings.attribute,
                attribute("emails", .binaryData, default: Data("[]".utf8))
            ])
        ]
        return model
    }()

    // MARK: - Methods

    /// Opens the store for reading only, for the widget.
    static func makeReadOnlyContainer() throws -> NSPersistentContainer {
        guard let databaseURL else { throw CocoaError(.fileNoSuchFile) }

        let description = NSPersistentStoreDescription(url: databaseURL)
        description.isReadOnly = true
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        let container = NSPersistentContainer(name: "Rail", managedObjectModel: model)
        try container.open([description])
        return container
    }

    // MARK: - Model

    /// Every entity has an `id`, and is named after its class.
    private static func entity(_ type: StoredObject.Type, _ properties: [NSAttributeDescription]) -> NSEntityDescription {
        let entity = NSEntityDescription()
        entity.name = String(describing: type)
        entity.managedObjectClassName = NSStringFromClass(type)
        entity.properties = [attribute("id", .uuid, default: UUID())] + properties
        return entity
    }

    /// An attribute with no default is optional: iCloud wants one or the other.
    static func attribute(_ name: String, _ type: NSAttributeDescription.AttributeType, default value: Any? = nil) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.type = type
        attribute.isOptional = value == nil
        attribute.defaultValue = value
        return attribute
    }

    private static func text(_ name: String) -> NSAttributeDescription { attribute(name, .string, default: "") }
    private static func integer(_ name: String) -> NSAttributeDescription { attribute(name, .integer64, default: 0) }
    private static func flag(_ name: String) -> NSAttributeDescription { attribute(name, .boolean, default: false) }
    private static func date(_ name: String) -> NSAttributeDescription { attribute(name, .date, default: Date()) }

    /// Pictures and PDFs, kept in files next to the store.
    private static func file(_ name: String) -> NSAttributeDescription {
        let file = attribute(name, .binaryData)
        file.allowsExternalBinaryDataStorage = true
        return file
    }

    private static func list(_ name: String) -> NSAttributeDescription {
        let list = attribute(name, .transformable, default: [Any]())
        list.valueTransformerName = NSValueTransformerName.secureUnarchiveFromDataTransformerName.rawValue
        return list
    }

    /// A settings struct, stored as one column per field.
    static func group(_ name: String, _ elements: [NSAttributeDescription], default value: [String: Any]? = nil) -> NSCompositeAttributeDescription {
        let group = NSCompositeAttributeDescription()
        group.name = name
        group.elements = elements
        group.isOptional = value == nil
        if let value { group.defaultValue = value }
        return group
    }
}

extension NSPersistentContainer {
    /// Loads the stores before returning, throwing the first error.
    nonisolated func open(_ descriptions: [NSPersistentStoreDescription]) throws {
        persistentStoreDescriptions = descriptions
        var failure: Error?
        loadPersistentStores { _, error in failure = failure ?? error }
        if let failure { throw failure }
    }
}

// MARK: - Stored Object

/// What every stored class shares: reading and writing its fields, and telling
/// SwiftUI when one changes.
///
/// The fields are written out by hand rather than with `@NSManaged`, which crashes when
/// a view still on screen reads a date of something just deleted.
nonisolated class StoredObject: NSManagedObject, Observable, Identifiable {
    private let registrar = ObservationRegistrar()
    /// The last `id` read, so a deleted object keeps its own.
    private var knownID = UUID()

    /// What the views reading any field of this object are really watching.
    private var changes: Int { 0 }

    var id: UUID {
        get {
            if let id: UUID = read("id") { knownID = id }
            return knownID
        }
        set { write("id", newValue) }
    }

    /// `Type()` means this one, whatever defaults the class's own initializer has.
    /// Without it that is `NSObject`'s, and inserting what it makes crashes.
    convenience init() {
        self.init(entity: Self.entity(), insertInto: nil)
        id = UUID()
    }

    /// The entity of the one shared model, so objects can be made before being inserted.
    override class func entity() -> NSEntityDescription {
        SharedStore.model.entitiesByName[String(describing: self)]!
    }

    func read<Value>(_ key: String) -> Value? {
        registrar.access(self, keyPath: \.changes)
        willAccessValue(forKey: key)
        defer { didAccessValue(forKey: key) }
        return primitiveValue(forKey: key) as? Value
    }

    /// Writing what is already there changes nothing, so it saves and redraws nothing.
    func write<Value: Equatable>(_ key: String, _ value: Value?) {
        let current: Value? = read(key)
        guard current != value else { return }
        registrar.withMutation(of: self, keyPath: \.changes) {
            willChangeValue(forKey: key)
            setPrimitiveValue(value, forKey: key)
            didChangeValue(forKey: key)
        }
    }

    /// Redraws the views showing this object, after iCloud changed it underneath them.
    func announceChange() {
        registrar.withMutation(of: self, keyPath: \.changes) {}
    }
}

extension NSManagedObjectContext {
    /// Every object of a class, or the ones `predicate` picks.
    nonisolated func all<Object: StoredObject>(_ type: Object.Type, where predicate: NSPredicate? = nil, sort: [NSSortDescriptor] = []) throws -> [Object] {
        let request = NSFetchRequest<Object>(entityName: String(describing: type))
        request.predicate = predicate
        request.sortDescriptors = sort
        return try fetch(request)
    }
}

extension NSPredicate {
    /// A stop carries the id of its train as its own.
    nonisolated static func stops(of trainID: UUID) -> NSPredicate { NSPredicate(format: "id == %@", trainID as CVarArg) }
    nonisolated static func seats(of trainID: UUID) -> NSPredicate { NSPredicate(format: "trainID == %@", trainID as CVarArg) }
}
