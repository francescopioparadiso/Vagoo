import Contacts
import ContactsUI
import UIKit

/// The system's contact picker over the app. It needs no permission: Vagoo is handed only
/// the card that is picked.
final class ContactPicker: NSObject, CNContactPickerDelegate {
    static let shared = ContactPicker()

    private var picked: ((_ name: String, _ photo: Data?) -> Void)?

    func pick(_ picked: @escaping (_ name: String, _ photo: Data?) -> Void) {
        self.picked = picked
        let picker = CNContactPickerViewController()
        picker.delegate = self
        // over whatever is on top
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(picker, animated: true)
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let name = contact.fullName.isEmpty ? CNContactFormatter.string(from: contact, style: .fullName) ?? "" : contact.fullName
        let photo = contact.isKeyAvailable(CNContactThumbnailImageDataKey) ? contact.thumbnailImageData : nil
        if !name.isEmpty { picked?(name, photo) }
    }
}
