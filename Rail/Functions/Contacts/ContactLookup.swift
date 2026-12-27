import Contacts
import Foundation

/// Name and photo of someone invited to a train, from the Contacts card that matches the
/// email, phone or name iCloud has for them: iCloud gives neither the photo nor, until they
/// join, the name. Read on this device, only with permission.
nonisolated enum ContactLookup {
    struct Card: Sendable {
        let name: String
        let photo: Data?
    }

    static var canAsk: Bool { CNContactStore.authorizationStatus(for: .contacts) == .notDetermined }

    /// All the contacts, or only the ones picked for limited access.
    static var isAllowed: Bool { [.authorized, .limited].contains(CNContactStore.authorizationStatus(for: .contacts)) }

    /// Asked once; later calls return the answer given.
    @discardableResult
    static func requestAccess() async -> Bool {
        guard canAsk else { return isAllowed }
        return (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Nil without permission or a match. A name counts only when exactly one card has it in
    /// full: "Francesco" alone would pick anyone's photo.
    static func card(email: String?, phone: String?, name: String) async -> Card? {
        await Task.detached { find(email: email, phone: phone, name: name) }.value
    }

    private static func find(email: String?, phone: String?, name: String) -> Card? {
        guard isAllowed else { return nil }
        let store = CNContactStore()
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactThumbnailImageDataKey] as [CNKeyDescriptor]
        func matches(_ predicate: NSPredicate) -> [CNContact] {
            (try? store.unifiedContacts(matching: predicate, keysToFetch: keys)) ?? []
        }

        let exact = email.flatMap { matches(CNContact.predicateForContacts(matchingEmailAddress: $0)).first }
            ?? phone.flatMap { matches(CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: $0))).first }
        if let exact { return Card(name: exact.fullName, photo: exact.thumbnailImageData) }

        guard !name.isEmpty else { return nil }
        let same = matches(CNContact.predicateForContacts(matchingName: name))
            .filter { $0.fullName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        return same.count == 1 ? Card(name: same[0].fullName, photo: same[0].thumbnailImageData) : nil
    }
}

nonisolated extension CNContact {
    /// Given name first, whatever order Contacts is set to show.
    var fullName: String { [givenName, familyName].filter { !$0.isEmpty }.joined(separator: " ") }
}
