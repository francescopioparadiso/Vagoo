import SwiftUI

// The onboarding's little videos, drawn in SwiftUI: sharp, in light and dark, in the
// device's language. Each is one timeline (seconds from its start, looping), so every
// move eases into the next.

// Every corner shares its centre with the one around it, so each radius is the inner one
// plus the room between the two: chip 17, card 25, panel 41. A panel is as tall as what
// it holds, so that room is the same on every side.

/// The Live Activity's chip, 34 high: its ends are half of that.
private let chipStyle = ChipStyle(font: .subheadline, vertical: 8, horizontal: 12)
private let chipHeight: CGFloat = 34
private let chipInset: CGFloat = 8
private let cardRadius = chipHeight / 2 + chipInset
/// Between the panel and its cards, and between a card and an app icon in its corner.
private let inset: CGFloat = 16
private let iconSize: CGFloat = 40
private let iconRadius = cardRadius - inset

/// Where nothing in it says how tall it is.
private let panelHeight: CGFloat = 280
private let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
private let panelShape = RoundedRectangle(cornerRadius: cardRadius + inset, style: .continuous)

// MARK: - Timeline

private func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }

/// 0...1 between two moments, easing in and out.
private func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
    let x = clamp((t - a) / (b - a))
    return x * x * (3 - 2 * x)
}

/// Like `ramp`, going a little past 1 before it settles: a pop.
private func pop(_ t: Double, _ a: Double, _ b: Double) -> Double {
    let x = clamp((t - a) / (b - a)) - 1
    return 1 + 2.7 * x * x * x + 1.7 * x * x
}

/// The first part of a text, growing with `progress`: typing.
private func typed(_ text: String, _ progress: Double) -> String {
    String(text.prefix(Int((Double(text.count) * progress).rounded(.down))))
}

/// A soft panel that plays a demo on a loop. `rest` is the moment it shows when Reduce
/// Motion is on: the finished picture.
private struct DemoPanel<Content: View>: View {
    let duration: Double
    let rest: Double
    @ViewBuilder let content: (Double) -> Content

    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                content(rest)
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: duration)
                    content(t)
                        // in at the start of each turn, out at its end
                        .opacity(ramp(t, 0, 0.4) * (1 - ramp(t, duration - 0.6, duration - 0.1)))
                }
            }
        }
        .frame(maxWidth: .infinity)
        // a picture, not text to read: it keeps its proportions
        .dynamicTypeSize(.large)
        .background(Color(.secondarySystemBackground))
        .clipShape(panelShape)
        .onAppear { start = .now }
        .accessibilityHidden(true)
    }
}

private extension View {
    func demoCard() -> some View { background(Color(.tertiarySystemBackground), in: cardShape) }

    /// Rises into place as `progress` goes from 0 to 1.
    func rising(_ progress: Double, from distance: CGFloat = 24) -> some View {
        opacity(progress).offset(y: distance * (1 - progress))
    }
}

/// The train every demo is about.
private enum Sample {
    static let departure = "Torino Porta Nuova", arrival = "Roma Termini"
    static let attributes = TrainActivityAttributes(logo: "FR", number: "9612", departureName: departure, arrivalName: arrival, trainID: UUID())
    static let ticket = TrainActivityAttributes.ContentState.Ticket(label: "4 – 12A", seatID: UUID())
    static let departureTime = time(8, 0), arrivalTime = time(12, 20)

    static let state: TrainActivityAttributes.ContentState = .init(
        departure: .init(name: departure, effective: departureTime, scheduled: departureTime, delay: 0),
        arrival: .init(name: arrival, effective: arrivalTime, scheduled: arrivalTime, delay: 0),
        platform: "14", targetName: "", targetDate: arrivalTime, targetRole: .arrival,
        hasDeparted: true, isCancelled: false, journeyEnd: arrivalTime
    )

    static func time(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    }
}

/// The Live Activity's card, the one every demo shows: the train, its two ends, and
/// something under them. The chips and the code sit in its corners.
private struct TrainCard<Chip: View, Footer: View>: View {
    @ViewBuilder var chip: Chip
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TrainTitle(attributes: Sample.attributes, logoHeight: 22, font: .title3)
                    .padding(.leading, 4)
                Spacer()
                chip
            }
            .frame(height: chipHeight)
            JourneyStations(state: Sample.state, spacing: 4)
                .font(.subheadline)
                .padding(.horizontal, 4)
            footer
        }
        .padding(chipInset)
    }
}

/// A chip as wide as it can be.
private func wideChip(_ text: LocalizedStringKey, _ color: Color, _ background: Color) -> some View {
    JourneyChip(background: background, foreground: color, style: chipStyle, fillsWidth: true) { Text(text) }
}

// MARK: - Search

/// Two stations are typed, and the train found settles under them and starts reporting.
struct SearchDemo: View {
    var body: some View {
        DemoPanel(duration: 8, rest: 6) { t in
            VStack(spacing: inset) {
                VStack(spacing: 0) {
                    field("arrow.up.right.circle.fill", "Departure", typed(Sample.departure, ramp(t, 0.6, 1.5)))
                    Divider().padding(.leading, 48)
                    field("arrow.down.right.circle.fill", "Arrival", typed(Sample.arrival, ramp(t, 1.7, 2.4)))
                }
                .demoCard()

                train(live: ramp(t, 4.2, 4.7))
                    .demoCard()
                    .rising(ramp(t, 2.7, 3.4))
            }
            .padding(inset)
        }
    }

    /// Its icon is as far from the top as from the side, in the card's corner.
    private func field(_ icon: String, _ placeholder: LocalizedStringKey, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .resizable()
                .frame(width: 22, height: 22)
                .foregroundStyle(Color.accentColor)
            if text.isEmpty {
                Text(placeholder).foregroundStyle(.tertiary)
            } else {
                Text(verbatim: text)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    /// As in Today: the wait first, then how it is running.
    private func train(live: Double) -> some View {
        TrainCard {} footer: {
            HStack(spacing: 8) {
                ZStack {
                    wideChip("Departure in \(12)m", .primary, Color.gray.opacity(0.15)).opacity(1 - live)
                    wideChip("On time", .green, Color.green.opacity(0.15)).opacity(live)
                }
                JourneyChip(background: JourneyPalette.platformBackground, style: chipStyle) {
                    PlatformLabel(platform: "3", isDeparture: true)
                }
            }
        }
    }
}

// MARK: - Assistant

/// A trip is asked for in plain words, and after a moment's thought its train comes up.
struct AssistantDemo: View {
    var body: some View {
        DemoPanel(duration: 8, rest: 6) { t in
            let found = ramp(t, 3, 3.6)
            VStack(alignment: .trailing, spacing: inset) {
                Text("Cheapest train to Rome on Friday")
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, inset)
                    .frame(height: 2 * cardRadius)
                    .background(Color.accentColor, in: cardShape)
                    .rising(ramp(t, 0.5, 1))

                answer
                    .demoCard()
                    .rising(found)
                    .overlay(alignment: .topLeading) { thinking(t).opacity(ramp(t, 1.2, 1.5) * (1 - found)) }
            }
            .padding(inset)
        }
    }

    private var answer: some View {
        TrainCard {} footer: {
            HStack(spacing: 8) {
                wideChip("Cheapest", .green, Color.green.opacity(0.15))
                JourneyChip(background: JourneyPalette.seatBackground, style: chipStyle) {
                    Text(29.9, format: .currency(code: "EUR"))
                }
            }
        }
    }

    /// Three dots, lighting up in turn.
    private func thinking(_ t: Double) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { dot in
                Circle()
                    .fill(.secondary.opacity(0.4 + 0.6 * max(0, sin((t - Double(dot) * 0.2) * 6))))
                    .frame(width: 8, height: 8)
            }
        }
        .padding(.horizontal, inset)
        .frame(height: 2 * cardRadius)
        .demoCard()
    }
}

// MARK: - Lock Screen

/// The Live Activity on a Lock Screen, built from its real pieces: the countdown runs
/// out at one stop and moves on to the next.
struct LockScreenDemo: View {
    /// When the train calls at the first stop.
    private let call = 4.0

    var body: some View {
        DemoPanel(duration: 9, rest: 2) { t in
            let moved = ramp(t, call, call + 0.5)
            VStack(spacing: 0) {
                Text(Sample.time(8, 55), format: .dateTime.hour().minute())
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer(minLength: 0)
                card(t, moved: moved)
                    .rising(ramp(t, 0.3, 1))
            }
            .padding(inset)
            .frame(height: panelHeight)
            .background {
                LinearGradient(colors: [.indigo, .blue, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            // whatever the phone is set to, as on the real one
            .environment(\.colorScheme, .dark)
        }
    }

    private func card(_ t: Double, moved: Double) -> some View {
        TrainCard {
            SeatChip(ticket: Sample.ticket, style: chipStyle)
        } footer: {
            HStack(spacing: 8) {
                JourneyChip(background: JourneyPalette.targetBackground, foreground: JourneyPalette.target, style: chipStyle, fillsWidth: true) {
                    ZStack {
                        countdown("Milano Centrale", max(0, call - t)).opacity(1 - moved)
                        countdown("Bologna Centrale", 3720 - (t - call)).opacity(moved)
                    }
                }
                JourneyChip(background: JourneyPalette.platformBackground, style: chipStyle) {
                    ZStack {
                        PlatformLabel(platform: "14", isDeparture: false).opacity(1 - moved)
                        PlatformLabel(platform: "17", isDeparture: false).opacity(moved)
                    }
                }
            }
        }
        .background(JourneyPalette.frost, in: cardShape)
    }

    private func countdown(_ station: String, _ seconds: Double) -> some View {
        let left = Int(seconds.rounded(.up))
        return HStack(spacing: 4) {
            Text(verbatim: station)
            Text("in")
            Text(verbatim: "\(left / 60):" + String(format: "%02d", left % 60)).monospacedDigit()
        }
    }
}

// MARK: - Alerts

/// The three alerts, worded as the real ones, dropping in one after the other.
struct AlertsDemo: View {
    var body: some View {
        DemoPanel(duration: 7, rest: 4) { t in
            VStack(spacing: inset) {
                banner(AlertText.departure(train: "FR 9612", station: Sample.departure, date: Sample.departureTime, delay: 0, lead: 1800))
                    .rising(ramp(t, 0.5, 1.1), from: -40)
                banner(AlertText.arrival(station: Sample.arrival, date: Sample.arrivalTime, delay: 0, lead: 1200))
                    .rising(ramp(t, 1.4, 2), from: -40)
                banner(AlertText.pass(name: String(localized: "Pass"), expiry: .now.addingTimeInterval(3 * 86_400), daysLeft: 3))
                    .rising(ramp(t, 2.3, 2.9), from: -40)
            }
            .padding(inset)
        }
    }

    private func banner(_ alert: AlertText.Content) -> some View {
        HStack(spacing: 12) {
            AppIconView(size: iconSize, radius: iconRadius)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: alert.title).fontWeight(.semibold)
                Text(verbatim: alert.body)
            }
            .font(.subheadline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(inset)
        .demoCard()
    }
}

// MARK: - Tickets

/// An email with a ticket is read, a light passing over it, and becomes a train with its
/// seat and code.
struct TicketDemo: View {
    /// A real code, Aztec like Trenitalia's, with a text long enough to make it as dense as a
    /// ticket's, 37 squares wide.
    private static let code = QRCodePayload.image(
        from: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.",
        symbology: .aztec
    ).flatMap(UIImage.init(data:)) ?? UIImage()

    var body: some View {
        DemoPanel(duration: 7.5, rest: 5) { t in
            let found = ramp(t, 2.4, 3.1)
            ticket
                .scaleEffect(0.95 + 0.05 * found)
                .opacity(found)
                .overlay {
                    email(read: ramp(t, 1, 2.2))
                        .opacity(1 - found)
                        .scaleEffect(1 - 0.05 * found)
                }
                .padding(inset)
        }
    }

    private func email(read: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "envelope.fill")
                    .foregroundStyle(.white)
                    .frame(width: iconSize, height: iconSize)
                    .background(Color.accentColor, in: .rect(cornerRadius: iconRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Trenitalia").font(.headline)
                    Text("Your ticket").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(Array([0.9, 1, 0.75, 0.55, 0, 0.95, 0.8, 0.6].enumerated()), id: \.offset) { _, width in
                Capsule()
                    .fill(.primary.opacity(0.12))
                    .frame(height: 8)
                    .containerRelativeFrame(.horizontal) { length, _ in max(0, length - 4 * inset - 64) * width }
            }
        }
        .padding(inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .demoCard()
        .overlay {
            GeometryReader { geo in
                LinearGradient(colors: [.clear, Color.accentColor.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 80)
                    .offset(y: (geo.size.height + 80) * read - 80)
            }
            .clipShape(cardShape)
        }
    }

    private var ticket: some View {
        TrainCard {
            SeatChip(ticket: Sample.ticket, style: chipStyle)
        } footer: {
            Image(uiImage: Self.code)
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                // the picture has a white edge of its own
                .padding(8)
                .frame(maxWidth: .infinity)
                .frame(height: 144)
                // as round as the chips, being as far from the card's edge
                .background(.white, in: .rect(cornerRadius: chipHeight / 2, style: .continuous))
        }
        .demoCard()
    }
}

// MARK: - People

/// Made-up people. Their pictures are as tall as a chip, so they sit in a card's corner the
/// same way.
private enum Person: Int, CaseIterable {
    case maria, alex, luca, anna

    var name: String { ["Maria Rossi", "Alex Bianchi", "Luca Verdi", "Anna Neri"][rawValue] }
    var address: String { ["maria@example.com", "", "+39 333 000 0000", ""][rawValue] }

    var picture: some View {
        Text(verbatim: ["👩🏻", "🧑🏼", "👨🏽‍🦱", "👩🏼‍🦰"][rawValue])
            .font(.system(size: 24))
            .frame(width: chipHeight, height: chipHeight)
            .background([Color.pink, .orange, .teal, .purple][rawValue].opacity(0.3), in: .circle)
    }
}

/// A row with a picture in its corner.
private func personRow(@ViewBuilder _ content: () -> some View) -> some View {
    HStack(spacing: 12) {
        content()
        Spacer(minLength: 0)
    }
    .lineLimit(1)
    .padding(chipInset)
    .frame(height: 2 * cardRadius)
}

/// One's own card is picked among the contacts, and its picture grows into the profile's.
/// Once picked, the real one.
struct CardDemo: View {
    let name: String?
    let photo: Data?

    private let mine = Person.alex

    var body: some View {
        if let name {
            VStack(spacing: 16) {
                PersonAvatar(name: name, photo: photo, size: 120)
                Text(verbatim: name).font(.title2.weight(.semibold))
            }
            .padding(inset)
            .frame(maxWidth: .infinity)
            .frame(height: panelHeight)
            .background(Color(.secondarySystemBackground), in: panelShape)
        } else {
            DemoPanel(duration: 6.5, rest: 5) { t in
                let chosen = ramp(t, 2.4, 3.3)
                VStack(spacing: inset) {
                    ForEach(Person.allCases, id: \.self) { person in
                        personRow {
                            person.picture.opacity(person == mine ? 0 : 1)
                            Text(verbatim: person.name)
                        }
                        .demoCard()
                        // pressed, then let go
                        .scaleEffect(person == mine ? 1 - 0.05 * ramp(t, 1.7, 1.9) * (1 - ramp(t, 2.1, 2.3)) : 1)
                        .rising(ramp(t, 0.2 + 0.15 * Double(person.rawValue), 0.7 + 0.15 * Double(person.rawValue)))
                        .opacity(1 - chosen)
                    }
                }
                .overlay { GeometryReader { geo in picked(chosen, t, in: geo.size) } }
                .padding(inset)
            }
        }
    }

    /// The picture, from its row's corner to the middle, large, and the name under it.
    private func picked(_ chosen: Double, _ t: Double, in size: CGSize) -> some View {
        let corner = chipInset + chipHeight / 2
        let row = CGFloat(mine.rawValue) * (2 * cardRadius + inset) + corner
        return ZStack {
            mine.picture
                .scaleEffect(1 + 2.5 * chosen)
                .offset(x: (corner - size.width / 2) * (1 - chosen), y: (row - size.height / 2) * (1 - chosen) - 24 * chosen)
                .opacity(ramp(t, 0.35, 0.85))
            Text(verbatim: mine.name)
                .font(.title2.weight(.semibold))
                .offset(y: 64)
                .rising(ramp(t, 2.9, 3.5), from: 8)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The people invited to a train: each address is recognised and gets its name and picture.
struct ContactsDemo: View {
    var body: some View {
        DemoPanel(duration: 7, rest: 5) { t in
            VStack(spacing: inset) {
                TrainCard {} footer: {}
                    .demoCard()
                    .rising(ramp(t, 0.2, 0.7))
                follower(.maria, t, from: 1.4)
                follower(.luca, t, from: 2.4)
            }
            .padding(inset)
        }
    }

    private func follower(_ person: Person, _ t: Double, from start: Double) -> some View {
        let known = ramp(t, start, start + 0.4)
        return personRow {
            ZStack {
                PersonAvatar(name: "", photo: nil, size: chipHeight).opacity(1 - known)
                person.picture.scaleEffect(pop(t, start, start + 0.6)).opacity(known)
            }
            ZStack(alignment: .leading) {
                Text(verbatim: person.address).foregroundStyle(.secondary).opacity(1 - known)
                Text(verbatim: person.name).opacity(known)
            }
        }
        .demoCard()
        .rising(ramp(t, start - 1, start - 0.5))
    }
}
