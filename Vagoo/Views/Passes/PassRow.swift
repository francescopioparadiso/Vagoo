import SwiftUI

struct PassRow: View {
    let pass: Pass
    let onTap: () -> Void
    let onStar: () -> Void

    private static let amber = Color(red: 1, green: 0.75, blue: 0)

    private var statusColor: Color { pass.is_principal ? Self.amber : (pass.isValid ? .green : .red) }
    private var statusIcon: String {
        pass.is_principal ? "star.fill" : (pass.isValid ? "checkmark.circle.fill" : "xmark.circle.fill")
    }

    private var timeRemaining: LocalizedStringKey {
        guard pass.isValid else {
            return "Expired on \(pass.expiry_date.formatted(.dateTime.day().month().year()))"
        }
        switch Calendar.current.dateComponents([.day], from: Date(), to: pass.expiry_date).day ?? 0 {
        case 0: return "Expires today"
        case 1: return "Expires tomorrow"
        case let days: return "Expires in \(days) days"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: statusIcon)
                .font(.largeTitle)
                // The star is wider than the check and the cross, so the room is
                // kept at the star's width and they sit in the middle of it.
                .frame(width: 44)
                .foregroundStyle(statusColor)
                .contentTransition(.symbolEffect(.replace.downUp.wholeSymbol, options: .nonRepeating))

            VStack(alignment: .leading, spacing: 1) {
                // What a pass is worth is the stretch of time it covers, so that
                // leads; its name says which kind of pass bought that stretch.
                Text(PassValidityPeriod.text(
                    name: pass.name,
                    start: pass.start_date,
                    end: pass.expiry_date
                ))
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)

                Text(pass.name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(timeRemaining)
                    .font(.footnote)
                    .foregroundStyle(statusColor)
            }

            Spacer(minLength: 8)

            if !pass.price.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(pass.price)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if pass.isValid {
                Button(action: onStar) {
                    Label(pass.is_principal ? "Remove Principal" : "Set Principal", systemImage: pass.is_principal ? "star.slash.fill" : "star.fill")
                }
                .tint(Self.amber)
            }
        }
    }
}
