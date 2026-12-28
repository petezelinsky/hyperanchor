import SwiftUI

/// A goal reached, as a small square of graphite on the shelf under the goals ahead. It is that goal's card in
/// little: its box, ticked, and the day it was, what it was, and at its foot the weeks it took. A tap unfolds it into the card.
struct GoalSquare: View {
    let model: GoalFaceModel
    let side: CGFloat
    /// The keyboard is on it.
    var lifted = false
    /// A moment ago it was its goal's card: it folds down from that (`GoalFold`). (And the other way round, when the goal is
    /// opened again: how large it is now says which of the two it is.)
    var from: Card?
    @Environment(TodayClock.self) private var clock

    /// The card as it stood on the page: so wide there, and so tall before it was scaled to that.
    struct Card: Equatable {
        let width, tall: CGFloat
    }

    static let radius = Tokens.Radius.card
    /// From one to the next.
    static let gap: CGFloat = 10

    /// Three of them fill the page's width; of more than three the next one looks in. Never so small that three lines of
    /// a name don't fit.
    static func side(_ width: CGFloat, count: Int) -> CGFloat {
        let room = width - 2 * GoalGrid.side - 2 * gap
        return max(116, (count > 3 ? room - 22 : room) / 3)
    }

    /// From its edge to what is in it, and its name's size: a little less on a small iPhone.
    nonisolated static func pad(_ side: CGFloat) -> CGFloat { side < 120 ? 12 : 14 }
    nonisolated static func words(_ side: CGFloat) -> CGFloat { side < 120 ? 14 : 15.5 }
    /// Its box; and from that to its name.
    nonisolated static let box: CGFloat = 18, under: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        Group {
            if let from { GoalFold(model: model, from: from, side: side) } else { face }
        }
        .frame(minWidth: 0, idealWidth: side, maxWidth: .infinity, minHeight: 0, idealHeight: side, maxHeight: .infinity, alignment: .topLeading)
        .background { GoalMaterial() }
        .clipShape(shape)
        .offset(y: lifted ? -3 : 0)
        .animation(Motion.out(Tokens.Motion.base), value: lifted)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var face: some View {
        let inks = GoalInks.of(won: true, dark: true)
        let pad = Self.pad(side)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                GoalCheck(full: true, size: Self.box, disc: inks.ink, tick: GoalMaterial.graphite.color)
                Spacer(minLength: 0)
                if let on = model.reachedAt {
                    Text(GoalWords.reachedOn(on, today: clock.today))
                        .font(.system(size: 11.5, weight: .medium))
                        .tracking(0.2)
                        .monospacedDigit()
                        .foregroundStyle(inks.ink2)
                        .lineLimit(1)
                }
            }
            Text(model.title)
                .font(.system(size: Self.words(side)))
                .tracking(-0.3)
                .foregroundStyle(inks.ink)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .frame(width: side - 2 * pad, alignment: .leading)
                .padding(.top, Self.under)
            Spacer(minLength: 6)
            weeks(inks)
        }
        .padding(pad)
    }

    /// Its weeks, as they stand on the card.
    private func weeks(_ inks: GoalInks) -> some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<GoalMath.weeks, id: \.self) { i in
                let done = i < model.weeks.count ? model.weeks[i].done : 0
                let full = CGFloat(min(done, GoalMath.weekSteps)) / CGFloat(GoalMath.weekSteps)
                UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5, style: .continuous)
                    .fill(i < model.weeks.count ? inks.ink : inks.well)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(1.5, full * 14))
            }
        }
        .frame(height: 14, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// A goal reached on its way between its card and its square, either way: its box, the day, its name and its weeks go from
/// where they stand on the one to where they stand on the other, and what the square has no room for is soon gone. Nothing
/// is ever empty or there twice. How large it is now says how far it is.
struct GoalFold: View {
    let model: GoalFaceModel
    let from: GoalSquare.Card
    let side: CGFloat
    /// The number as it counts up, and how far the weeks have risen (`GoalMoment`).
    var count: Int?
    var risen = 1.0
    @Environment(TodayClock.self) private var clock
    /// How wide the name's letters run on the card and on the square, for each point of their size.
    private let onCard, onSquare: Letters

    init(model: GoalFaceModel, from: GoalSquare.Card, side: CGFloat, count: Int? = nil, risen: Double = 1) {
        self.model = model
        self.from = from
        self.side = side
        self.count = count
        self.risen = risen
        onCard = Letters(model.title, size: 24, tracking: -0.72)
        onSquare = Letters(model.title, size: GoalSquare.words(side), tracking: -0.3)
    }

    /// A line of letters: its width without any tracking, and with it, for a font one point large.
    private struct Letters {
        let size, bare, wide: CGFloat
        let count: Int

        @MainActor
        init(_ text: String, size: CGFloat, tracking: CGFloat) {
            self.size = size
            count = max(1, text.count)
            bare = Self.width(text, size) / size
            wide = bare + tracking * CGFloat(count) / size
        }

        /// The tracking that makes the line so wide.
        func tracking(_ wide: CGFloat) -> CGFloat { (wide - bare) * size / CGFloat(count) }

        /// (Measured once.)
        @MainActor private static var known: [String: CGFloat] = [:]
        @MainActor private static func width(_ text: String, _ size: CGFloat) -> CGFloat {
            let key = "\(size) \(text)"
            if let width = known[key] { return width }
            if known.count > 60 { known = [:] }
            let width = (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width
            known[key] = width
            return width
        }
    }

    /// Where everything stands at one size.
    private struct Place {
        let now: CGSize
        /// 0 the card, 1 the square.
        let k: Double
        /// How large the card was on the page, of its full size; and the square's own margin.
        let card, pad: CGFloat

        init(_ now: CGSize, from: GoalSquare.Card, side: CGFloat) {
            self.now = now
            k = min(1, max(0, (from.width - now.width) / max(1, from.width - side)))
            card = from.width / GoalCardSize.width
            pad = GoalSquare.pad(side)
        }

        /// From the card's measure (at its full size) to the square's.
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a * card + (b - a * card) * CGFloat(k) }
        func soft(_ a: Double, _ b: Double) -> Double { SkyMath.smooth(a, b, k) }
        /// What only the card has.
        var gone: Double { 1 - soft(0, 0.36) }
        var scale: CGFloat { now.width / GoalCardSize.width }
        /// The middle of the box at its head.
        var box: CGPoint { CGPoint(x: mix(GoalRing.center.x, pad + GoalSquare.box / 2), y: mix(GoalRing.center.y, pad + GoalSquare.box / 2)) }
    }

    private static let inks = GoalInks.of(won: true, dark: true)

    var body: some View {
        GeometryReader { box in
            let at = Place(box.size, from: from, side: side)
            ZStack(alignment: .topLeading) {
                words(at)
                if let big = model.big { number(big, at) }
                foot(at)
                weeks(at)
                head(at)
            }
        }
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }

    /// Its box and the day it was reached.
    private func head(_ at: Place) -> some View {
        let size = at.mix(GoalRing.size, GoalSquare.box)
        return ZStack(alignment: .topLeading) {
            GoalCheck(full: true, disc: Self.inks.ink, tick: GoalMaterial.graphite.color)
                .scaleEffect(size / GoalRing.size)
                .position(at.box)
            Text(tr("Reached"))
                .foregroundStyle(Self.inks.ink)
                .fixedSize()
                .scaleEffect(at.scale, anchor: .leading)
                .frame(height: at.box.y * 2)
                .offset(x: at.box.x + size / 2 + 8 * at.scale)
                .opacity(at.gone)
            if let on = model.reachedAt {
                Text(GoalWords.reachedOn(on, today: clock.today))
                    .monospacedDigit()
                    .foregroundStyle(Self.inks.ink2)
                    .fixedSize()
                    .scaleEffect(at.mix(12, 11.5) / 12, anchor: .trailing)
                    .frame(width: max(0, at.now.width - at.mix(24, at.pad)), height: at.box.y * 2, alignment: .trailing)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .tracking(0.2)
    }

    /// What it was, in the card's lines and then in the square's: at every step of the way the letters of the one stand on
    /// those of the other, and where it is quickest the one gives way to the other. Under it, on the card, why.
    private func words(_ at: Place) -> some View {
        let small = GoalSquare.words(side), size = at.mix(24, small)
        let room = side - 2 * at.pad, wide = onCard.wide + (onSquare.wide - onCard.wide) * CGFloat(at.k)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 11) {
                Text(model.title)
                    .font(.system(size: 24))
                    .tracking(onCard.tracking(wide))
                    .foregroundStyle(Self.inks.ink)
                    .lineLimit(3)
                if !model.notes.isEmpty {
                    Text(model.notes)
                        .font(.system(size: 14))
                        .lineSpacing(21 - 14 * 1.2)
                        .foregroundStyle(Self.inks.ink2)
                        .lineLimit(3)
                        .opacity(at.gone)
                }
            }
            .frame(width: GoalCardSize.width - 50, height: max(30, from.tall - (model.big == nil ? 163 : 243)), alignment: .topLeading)
            .clipped()
            .scaleEffect(size / 24, anchor: .topLeading)
            .opacity(1 - at.soft(0.36, 0.52))
            Text(model.title)
                .font(.system(size: small))
                .tracking(onSquare.tracking(wide))
                .foregroundStyle(Self.inks.ink)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .frame(width: room, height: max(20, room - GoalSquare.box - GoalSquare.under - 20), alignment: .topLeading)
                .scaleEffect(size / small, anchor: .topLeading)
                .opacity(at.soft(0.3, 0.46))
        }
        .multilineTextAlignment(.leading)
        .offset(x: at.mix(26, at.pad), y: at.mix(60, at.pad + GoalSquare.box + GoalSquare.under))
    }

    /// The large number stands where it does on a card, over its weeks.
    private func number(_ big: GoalFaceModel.Big, _ at: Place) -> some View {
        let size: CGFloat = big.number >= 1000 ? 58 : 76, close = -0.055 * size
        return HStack(alignment: .firstTextBaseline, spacing: 9 + close) {
            // (Its last figure keeps the words beside it in their place while it counts.)
            Text.figures(GoalWords.number(big.number), close: close)
                .hidden()
                .overlay(alignment: .leading) { Text.figures(GoalWords.number(count ?? big.number), close: close).fixedSize() }
                .font(.system(size: size, weight: .light))
                .monospacedDigit()
                .foregroundStyle(Self.inks.ink)
            Text(big.words)
                .font(.system(size: 13))
                .foregroundStyle(Self.inks.ink2)
        }
        .fixedSize()
        .frame(height: 78)
        .scaleEffect(at.scale, anchor: .bottomLeading)
        .frame(width: at.now.width, height: max(0, at.now.height - 105 * at.scale), alignment: .bottomLeading)
        .offset(x: 23 * at.scale)
        .opacity(at.gone)
    }

    /// "4 done in 12 weeks", at the card's foot.
    private func foot(_ at: Place) -> some View {
        GoalFace.caption(model, inks: Self.inks)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Self.inks.ink2)
            .fixedSize()
            .frame(height: 16)
            .scaleEffect(at.scale, anchor: .bottomLeading)
            .frame(width: at.now.width, height: max(0, at.now.height - 26 * at.scale), alignment: .bottomLeading)
            .offset(x: 26 * at.scale)
            .opacity(at.gone)
    }

    /// Its weeks: on the card as many as there were, on a line; on the square twelve, across all of it.
    private func weeks(_ at: Place) -> some View {
        let weeks = model.weeks, risen = risen, side = side
        return Canvas { ctx, all in
            let n = GoalMath.weeks
            let gap = at.mix(4, 2.5), wide = at.mix(15, (side - 2 * at.pad - 2.5 * CGFloat(n - 1)) / CGFloat(n))
            let left = at.mix(26, at.pad), foot = all.height - at.mix(51, at.pad)
            let tall = at.mix(30, 14), least = at.mix(2, 1.5), round = at.mix(3, 1.5)
            if at.gone > 0 {
                ctx.fill(Path(CGRect(x: left, y: foot - 1, width: max(0, all.width - left - 24 * at.scale), height: 1)),
                         with: .color(.white.opacity(0.18 * at.gone)))
            }
            for i in 0..<n {
                let x = left + CGFloat(i) * (wide + gap)
                let there = i < weeks.count
                // They rise one after another.
                let up = min(1, max(0, risen * 1.9 - Double(i) * 0.075))
                let full = there ? CGFloat(min(weeks[i].done, GoalMath.weekSteps)) / CGFloat(GoalMath.weekSteps) * CGFloat(1 - pow(1 - up, 3)) : 0
                let high = max(least, full * tall)
                let bar = UnevenRoundedRectangle(topLeadingRadius: min(round, high), topTrailingRadius: min(round, high), style: .continuous)
                    .path(in: CGRect(x: x, y: foot - high, width: wide, height: high))
                // (This week is gray on the card; the weeks still to come are only on the square.)
                let ink = !there ? 0.18 * at.k : i == weeks.count - 1 ? 0.5 + 0.5 * at.k : 1
                ctx.fill(bar, with: .color(.white.opacity(ink)))
            }
        }
        // (The words are larger than the box they fold into: what is under them goes by the box.)
        .frame(width: at.now.width, height: at.now.height)
        .allowsHitTesting(false)
    }
}

/// A goal's own box: an open ring while it is ahead, and once it is reached a full disc with the tick, which draws itself.
struct GoalCheck: View {
    let full: Bool
    var size: CGFloat = GoalRing.size
    let disc: Color
    let tick: Color
    @State private var drawn: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(full: Bool, size: CGFloat = GoalRing.size, disc: Color, tick: Color) {
        self.full = full
        self.size = size
        self.disc = disc
        self.tick = tick
        _drawn = State(initialValue: full ? 1 : 0)
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(.checkRing, lineWidth: 1.5)
                .opacity(full ? 0 : 1)
            Circle().fill(disc)
                .scaleEffect(full ? 1 : 0.6)
                .opacity(full ? 1 : 0)
            Checkmark()
                .trim(from: 0, to: drawn)
                .stroke(tick, style: StrokeStyle(lineWidth: max(1.6, size * 0.085), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.72, height: size * 0.72)
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: Tokens.Motion.fast), value: full)
        .onChange(of: full) { _, now in
            withAnimation(reduceMotion || !now ? nil : Motion.out(Tokens.Motion.base).delay(0.08)) { drawn = now ? 1 : 0 }
        }
        .accessibilityHidden(true)
    }
}

/// The sign of a goal reached, at the end of its road.
struct GoalReachedSign: View {
    let size: CGFloat

    var body: some View { GoalCheck(full: true, size: size, disc: .ink, tick: .sheetBand) }
}
