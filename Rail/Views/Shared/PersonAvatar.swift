import SwiftUI
import UIKit

/// Someone's photo in a circle, else their initials on grey as in Contacts, else a figure.
struct PersonAvatar: View {
    let name: String
    let photo: Data?
    var size: CGFloat = 34

    private var initials: String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter == true }
        return [words.first, words.count > 1 ? words.last : nil].compactMap { $0?.first }.map(String.init).joined().uppercased()
    }

    var body: some View {
        ZStack {
            if let image = photo.flatMap(UIImage.init) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color(white: 0.6)
                // an email or a number has no initials
                if initials.isEmpty || name.contains("@") {
                    Image(systemName: "person.fill").font(.system(size: size * 0.5))
                } else {
                    Text(verbatim: initials).font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                }
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}
