import SwiftUI

/// The usual segmented control, 40 high: SwiftUI's own only comes in 32 or 48.
struct SegmentedPicker<Value: Hashable>: UIViewRepresentable {
    @Binding var selection: Value
    let values: [Value]
    let title: (Value) -> LocalizedStringResource

    func makeUIView(context: Context) -> UISegmentedControl {
        let titles = values.map { value in
            var title = title(value)
            title.locale = context.environment.locale
            return String(localized: title)
        }
        let control = UISegmentedControl(items: titles)
        control.setTitleTextAttributes([.font: UIFont.preferredFont(forTextStyle: .subheadline)], for: .normal)
        control.addAction(UIAction { [$selection, values] action in
            guard let control = action.sender as? UISegmentedControl else { return }
            $selection.wrappedValue = values[control.selectedSegmentIndex]
        }, for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        control.selectedSegmentIndex = values.firstIndex(of: selection) ?? 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: 40)
    }
}
