import SwiftUI

/// Seven days as Analytics draws them (`DoneChart`): its bars, each with its number on top and its name under it,
/// and its soft band on the day that is picked. The profile has the week gone by on them, the agent the days ahead.
struct SevenDays: View {
    struct Day: Hashable {
        var bar: Bars.Bar
        let name: String
        /// Today: its name stands out.
        var now = false
        /// What VoiceOver says of it.
        var said = ""
    }

    let days: [Day]
    /// The day the band lies on.
    var picked: Int?
    /// A tap on a day; a finger that slides along them, and lets go.
    let tap: (Int) -> Void
    var slide: (Int) -> Void = { _ in }
    var lift: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the band was last: it goes out where it lies.
    @State private var last = 0

    /// From the bars to the names; how far the band reaches over the bars, and under the names.
    private static let gap: CGFloat = 9, over: CGFloat = 26, under: CGFloat = 5
    /// The room the numbers take over the highest bar.
    static let head: CGFloat = 26

    var body: some View {
        VStack(spacing: Self.gap) {
            Bars(bars: days.map(\.bar))
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                    let on = picked.map { $0 == i } ?? day.now
                    Text(day.name)
                        .type(Tokens.Typography.caption, weight: on ? .semibold : .medium)
                        .foregroundStyle(on ? .ink : .ink3)
                        .fixedSize()
                        .frame(minWidth: 0, maxWidth: .infinity)
                }
            }
        }
        .accessibilityHidden(true)
        .overlay {
            GeometryReader { room in
                let slot = room.size.width / CGFloat(max(1, days.count))
                let at = { (p: CGPoint) in min(days.count - 1, max(0, Int(p.x / max(1, slot)))) }
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.press)
                        .frame(width: slot * 0.8, height: room.size.height + Self.over + Self.under)
                        .offset(x: (CGFloat(picked ?? last) + 0.1) * slot, y: -Self.over)
                        .opacity(picked == nil ? 0 : 1)
                        .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.base), value: picked)
                    PointerPad(scrubs: true) { event in
                        switch event {
                        case .tap(let p): tap(at(p))
                        case .hold(let p): slide(at(p))
                        case .lift: lift()
                        case .down, .up, .hover, .leave, .away: break
                        }
                    }
                    .frame(width: room.size.width, height: room.size.height + Self.over + Self.under)
                    .offset(y: -Self.over)
                }
            }
            .accessibilityHidden(true)
        }
        .overlay { spoken }
        .padding(.top, Self.head)
        // (Seven names stand in a phone's width.)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onChange(of: picked) { _, now in if let now { last = now } }
    }

    private var spoken: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(day.said)
                    .accessibilityAddTraits(picked == i ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { tap(i) }
                    .accessibilityIdentifier("day.\(i)")
            }
        }
        .allowsHitTesting(false)
    }
}

/// The large light number of a card and the words beside it, as the result on Analytics has them. At the largest text sizes the
/// words go under it.
struct CardNumber: View {
    let number: Int?
    let words: String
    var size: CGFloat = 50
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        layout {
            Text.figures(number.map(UsageSummary.count) ?? "–", close: -0.05 * size)
                .font(.system(size: size, weight: .light))
                .monospacedDigit()
                .foregroundStyle(.ink)
                .contentTransition(.numericText(value: Double(number ?? 0)))
            Text(words)
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink2)
                .contentTransition(.opacity)
                .padding(.leading, large ? 3 : 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // (The figures' own room over them and under them isn't the card's.)
        .padding(.leading, -3)
        .padding(.vertical, -size * 0.08)
    }
}
