import SwiftUI

// The few parts every page and every sheet is made of, each said once, so that one thing looks the same wherever
// it stands. A card is paper with a hairline round it. Over cards stands a small name in ink, and in gray what goes with it.
// What can be pressed on paper is a flat gray capsule; glass is only what floats over the page.

enum Card {
    /// One rounding for every card, the goals' own: in a list, on a page, in a sheet.
    nonisolated static let radius: CGFloat = Tokens.Radius.card
    nonisolated static let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    /// From a card's edge to its words.
    static let side: CGFloat = 16
}

extension ShapeStyle where Self == Color {
    /// The gray of what can be pressed on paper, and of the day a finger is on.
    static var press: Color { .ink.opacity(0.055) }
    /// The same, chosen or held down; and what a measure is measured against.
    static var chosen: Color { .ink.opacity(0.1) }
    /// A sign that can't be pressed just now: plainly there, and as plainly out of work.
    static var off: Color { .ink.opacity(0.36) }
}

/// A part's name over its cards: in ink, and beside it in gray what goes with it.
struct PartName: View {
    let name: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name).fontWeight(.semibold).foregroundStyle(.ink)
            if let note { Text(note).monospacedDigit().foregroundStyle(.ink3) }
        }
        .font(.token(Tokens.Typography.footnote))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// How much there is of something: ink on a pale capsule, one height wherever it is. `after`: how much there would be.
struct ShareBar: View {
    let share: Double
    var after: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var come = false

    var body: some View {
        Capsule()
            .fill(.chosen)
            .overlay(alignment: .leading) {
                GeometryReader { room in
                    let full = come || reduceMotion ? room.size.width : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.ink.opacity(0.22)).frame(width: full * share)
                        Capsule().fill(.ink).frame(width: full * min(share, after ?? share))
                    }
                }
            }
            .clipShape(Capsule())
            .frame(height: 8)
            .animation(Motion.choose(Motion.out(Tokens.Motion.data), reduceMotion: reduceMotion), value: come)
            .animation(Motion.choose(Motion.out(Tokens.Motion.data), reduceMotion: reduceMotion), value: share)
            .animation(Motion.choose(Motion.out(Tokens.Motion.move), reduceMotion: reduceMotion), value: after)
            .onAppear { come = true }
            .accessibilityHidden(true)
    }
}
