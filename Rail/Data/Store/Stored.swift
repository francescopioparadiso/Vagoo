import SwiftUI
import CoreData
import Combine

/// The stored objects of one kind, kept up to date in a view:
///
///     @Stored private var trains: [Train]
///
/// It follows objects coming and going; the fields of each one are followed by the
/// views that read them, see `StoredObject`.
@propertyWrapper
struct Stored<Object: StoredObject>: DynamicProperty {
    @Environment(\.managedObjectContext) private var context
    @StateObject private var list = StoredList<Object>()

    private let predicate: NSPredicate?
    private let sort: [NSSortDescriptor]

    init(where predicate: NSPredicate? = nil, sort: [NSSortDescriptor] = []) {
        self.predicate = predicate
        self.sort = sort
    }

    var wrappedValue: [Object] { list.objects }

    func update() {
        list.follow(context, where: predicate, sort: sort)
    }
}

final class StoredList<Object: StoredObject>: ObservableObject {
    private(set) var objects: [Object] = []

    private var context: NSManagedObjectContext?
    private var predicate: NSPredicate?
    private var sort: [NSSortDescriptor] = []
    private var changes: AnyCancellable?

    func follow(_ context: NSManagedObjectContext, where predicate: NSPredicate?, sort: [NSSortDescriptor]) {
        guard context !== self.context || predicate != self.predicate || sort != self.sort else { return }
        self.context = context
        self.predicate = predicate
        self.sort = sort
        fetch()
        changes = NotificationCenter.default
            .publisher(for: .NSManagedObjectContextObjectsDidChange, object: context)
            .sink { [weak self] in self?.contextChanged($0) }
    }

    private func contextChanged(_ note: Notification) {
        var keys = [NSInsertedObjectsKey, NSDeletedObjectsKey, NSRefreshedObjectsKey, NSInvalidatedObjectsKey]
        // a changed field moves an object in or out only where there is a filter or an order
        if predicate != nil || !sort.isEmpty { keys.append(NSUpdatedObjectsKey) }

        let isAffected = note.userInfo?[NSInvalidatedAllObjectsKey] != nil || keys.contains { key in
            (note.userInfo?[key] as? Set<NSManagedObject>)?.contains { $0 is Object } ?? false
        }
        guard isAffected else { return }
        objectWillChange.send()
        fetch()
    }

    private func fetch() {
        objects = (try? context?.all(Object.self, where: predicate, sort: sort)) ?? []
    }
}
