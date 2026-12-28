import SwiftUI

extension AddTrainView {
    var chooseStopsView: some View {
        ZStack(alignment: .bottom) {
            List {
                ForEach(stopsFetched.enumerated(), id: \.offset) { index, stop in
                    let name = stop["name"] as? String ?? ""
                    let time = stop["ref_time"] as? Date ?? .distantPast
                    let isSelected = stopsSelected.contains { $0["name"] as? String == name }

                    Button {
                        toggleStop(at: index)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title)
                                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                .contentTransition(.symbolEffect(.replace.downUp.wholeSymbol, options: .nonRepeating))

                            Text(name)
                                .font(.subheadline)
                                .lineLimit(2)
                                .truncationMode(.tail)
                                .minimumScaleFactor(0.5)

                            Spacer(minLength: 16)

                            Text(time, format: .dateTime.hour().minute())
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                        .fontDesign(appFontDesign)
                        .foregroundStyle(Color.primary)
                        .padding(4)
                        .contentShape(Rectangle())
                    }
                    .listRowSeparator(index == 0 ? .hidden : .visible, edges: .top)
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .listStyle(.insetGrouped)
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, 120, for: .scrollContent)

            Button {
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.title)
                        .foregroundStyle(Color.yellow.mix(with: .black, by: 0.05))
                        .symbolEffect(.wiggle.byLayer, options: .repeat(.periodic(delay: 5.0)))

                    Text("Choose only the departure and arrival stations. Intermediate stops are selected automatically.")
                        .font(.footnote)
                        .multilineTextAlignment(.leading)
                }
                .fontDesign(appFontDesign)
                .symbolRenderingMode(.hierarchical)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.yellow.opacity(0.05))
            .foregroundStyle(Color.yellow.mix(with: .black, by: 0.1))
            .padding(.horizontal, 24).padding(.bottom, 24)
            .allowsHitTesting(false)
        }
        .toolbar(.hidden, for: .tabBar)
    }

    /// Taps select a stretch of the route: outside it, the stretch grows up to the
    /// stop tapped; inside it, it ends just before.
    private func toggleStop(at index: Int) {
        let selected = stopsSelected.compactMap { stop -> Int? in
            guard let name = stop["name"] as? String else { return nil }
            return stopsFetched.firstIndex { $0["name"] as? String == name }
        }.sorted()
        let first = selected.first ?? index
        let last = selected.last ?? index

        stopsSelected = selected.contains(index)
            ? Array(stopsFetched[first..<index])
            : Array(stopsFetched[min(first, index)...max(last, index)])
    }
}
