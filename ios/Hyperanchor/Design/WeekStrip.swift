import SwiftUI

/// The days of the week, all of them there to be seen: those that count lie on one gray band, which parts where a day is left out. It
/// answers the finger at once: under it a day begins to come off, or a drop begins to grow, and as it lifts that is done. A finger drawn
/// along them does so with several.
struct WeekStrip: View {
    @Binding var days: Weekdays
    @State private var width: CGFloat = 0
    /// What the finger that is drawn along them does: takes days in, or leaves them out.
    @State private var takes: Bool?
    /// The one a finger is on.
    @State private var under: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 44

    var body: some View {
        let letters = Dates.weekdayNames(.least), names = Dates.weekdayNames(.full), on = (0..<7).map { days.on(of($0)) }
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                Text(letters[i])
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(on[i] ? .ink : .ink3)
                    .opacity(on[i] ? 1 : 0.6)
                    .scaleEffect(under == i && !reduceMotion ? 0.86 : 1)
                    .frame(maxWidth: .infinity, minHeight: Self.height)
                    .accessibilityLabel(names[i])
                    .accessibilityAddTraits(on[i] ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { set(i, !on[i]) }
            }
        }
        .background { WeekBand(on: Seven(on, under: reduceMotion ? nil : under)).fill(.chosen) }
        // (On its way at once, and there before the finger is on the next one.)
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.24), value: days)
        .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0), value: under)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay {
            PointerPad(scrubs: true, holds: false) { event in
                switch event {
                case .down(let at): under = cell(at)
                case .up: under = nil
                case .tap(let at):
                    under = nil
                    set(cell(at), !days.on(of(cell(at))))
                case .hold(let at):
                    let i = cell(at), take = takes ?? !days.on(of(i))
                    (takes, under) = (take, nil)
                    set(i, take)
                case .lift: takes = nil
                case .hover, .leave, .away: break
                }
            }
        }
        .sensoryFeedback(.selection, trigger: days)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Repeat"))
        .accessibilityIdentifier("run.days")
    }

    private func of(_ i: Int) -> Int { (i + DayKey.weekStart) % 7 }
    private func cell(_ at: CGPoint) -> Int { min(6, max(0, Int(at.x / max(1, width / 7)))) }

    /// (One day at least is left. Once a month, none of them counts: the first one that is taken is the only one.)
    private func set(_ i: Int, _ take: Bool) {
        guard take != days.on(of(i)), take || days.count > 1 else { return }
        if days.monthDay != nil { days = .day(of(i)) } else if take { days.insert(.day(of(i))) } else { days.remove(.day(of(i))) }
    }
}

/// The band under the days that count: one piece for days in a row, round at its ends. A day left out comes off it as a drop does:
/// the ends beside it draw back and close, always round, and what was between them shrinks into its own middle; taken back, the drop
/// grows until it runs together with its neighbours. Where two of them touch they hold on to each other a little, as water does.
private struct WeekBand: Shape {
    var on: Seven

    var animatableData: Seven {
        get { on }
        set { on = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let cell = rect.width / 7, round = rect.height / 2
        var band = Path()
        for i in 0..<7 where on[i] > 0.01 {
            // (A little more than there is to it, as it lands.)
            func there(_ j: Int) -> CGFloat { (0..<7).contains(j) ? CGFloat(max(0, min(1.05, on[j]))) : 0 }
            let here = there(i), mid = rect.minX + (CGFloat(i) + 0.5) * cell
            // (Half of its own place, and with a neighbour the round end lies under that one: together they are straight.)
            let left = here * cell / 2 + round * min(here, there(i - 1)), right = here * cell / 2 + round * min(here, there(i + 1))
            let high = min(rect.height, left + right)
            band.addRoundedRect(in: CGRect(x: mid - left, y: rect.midY - high / 2, width: left + right, height: high),
                                cornerSize: CGSize(width: high / 2, height: high / 2), style: .circular)
        }
        // (They let go before the last thread between them would be a point.)
        let near = max(0, min(1, (on.least - 0.36) / 0.44)), holds = 9 * near * near * (3 - 2 * near)
        return holds > 0.4 && on.least < 1 ? Path(Self.soft(band.cgPath, by: holds)) : band
    }

    /// The same with every hollow in it rounded: made larger all round, and smaller again by as much.
    private static func soft(_ path: CGPath, by r: CGFloat) -> CGPath {
        func edge(_ path: CGPath) -> CGPath { path.copy(strokingWithWidth: 2 * r, lineCap: .round, lineJoin: .round, miterLimit: 1) }
        let one = path.normalized(using: .winding), wide = one.union(edge(one), using: .winding)
        return wide.subtracting(edge(wide), using: .winding)
    }
}

/// How much of each of seven days is there, on its way.
struct Seven: VectorArithmetic {
    private var all = SIMD8<Double>.zero

    init() {}
    /// `under`: the one a finger is on is already on its way.
    init(_ on: [Bool], under: Int? = nil) { for i in 0..<min(8, on.count) { all[i] = on[i] ? (under == i ? 0.8 : 1) : (under == i ? 0.42 : 0) } }

    subscript(_ i: Int) -> Double { all[i] }
    /// How much there is of the one that is least there of those on their way (1: none is).
    var least: Double { (0..<7).map { all[$0] }.filter { $0 > 0.001 && $0 < 0.999 }.min() ?? 1 }

    static var zero: Seven { Seven() }
    static func + (a: Seven, b: Seven) -> Seven { var c = a; c.all += b.all; return c }
    static func - (a: Seven, b: Seven) -> Seven { var c = a; c.all -= b.all; return c }
    mutating func scale(by k: Double) { all *= k }
    var magnitudeSquared: Double { (all * all).sum() }
}
