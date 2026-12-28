import SwiftUI

extension Image {
    /// A symbol that keeps its colour in a menu, which draws them all in the text's.
    static func menuIcon(_ name: String, color: UIColor) -> Image {
        Image(uiImage: UIImage(systemName: name)?.withTintColor(color, renderingMode: .alwaysOriginal) ?? UIImage())
    }
}
