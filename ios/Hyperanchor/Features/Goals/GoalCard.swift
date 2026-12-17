import SwiftUI
import UIKit

/// The size of a goal's card, as on the web: the grid, the row and the open goal all draw it at this size (the grid and
/// the row scale it as a whole).
enum GoalCardSize {
    static let width: CGFloat = GoalGrid.cardWidth
    static let height: CGFloat = GoalGrid.cardHeight
}

// MARK: - What a face shows

/// What a goal's face shows (`Face` on the web): what the goal is and why, by when, its large number and its weeks.
struct GoalFaceModel: Equatable {
    /// The large number of a goal and the words beside it: "144" "days left".
    struct Big: Equatable {
        let number: Int
        let words: String
    }

    /// Names the goal to the bars' memory of how full its weeks were ("new" for the empty card).
    var id: String
    var title: String
    var notes: String
    var due: GoalMath.Due
    /// "✦ AI" in the corner of its weeks: the goal has "Plan with AI" on, and this server plans.
    var ai: Bool
    var reachedAt: String?
    /// Drawn as reached: the black material, "✓ Reached" and the day.
    var won: Bool
    /// The empty card: the question where a title would be.
    var empty: Bool
    var weeks: [GoalMath.Week]
    var inWeeks: Int
    var big: Big?

    /// The card of a goal still to be written: "What do you want to reach?"
    static func empty(today: DayKey) -> GoalFaceModel {
        let none = GoalMath.Progress.none(today: today)
        return GoalFaceModel(id: "new", title: "", notes: "", due: .noRush, ai: false, reachedAt: nil, won: false, empty: true,
                             weeks: none.weeks, inWeeks: 0, big: nil)
    }

    /// A goal's face; `draft` puts what is being written on it (the open goal's cover).
    init(goal: Goal?, draft: GoalDraft? = nil, progress: GoalMath.Progress, today: DayKey, aiOffered: Bool, won: Bool) {
        let due = draft?.due ?? goal.map(GoalMath.Due.init(of:)) ?? .noRush
        self.init(id: goal?.id ?? "new", title: draft?.title ?? goal?.title ?? "", notes: draft?.notes ?? goal?.notes ?? "", due: due,
                  ai: aiOffered && (draft?.ai ?? goal?.ai ?? false), reachedAt: goal?.reachedAt, won: won, empty: false,
                  weeks: progress.weeks, inWeeks: progress.inWeeks, big: won ? nil : Self.big(due: due, today: today))
    }

    init(id: String, title: String, notes: String, due: GoalMath.Due, ai: Bool, reachedAt: String?, won: Bool, empty: Bool,
         weeks: [GoalMath.Week], inWeeks: Int, big: Big?) {
        self.id = id
        self.title = title
        self.notes = notes
        self.due = due
        self.ai = ai
        self.reachedAt = reachedAt
        self.won = won
        self.empty = empty
        self.weeks = weeks
        self.inWeeks = inWeeks
        self.big = big
    }

    /// The large number: the days left until the deadline ("0 days left" on the day itself, "3 days overdue" after it).
    /// A goal with no deadline has none (nor has one reached, or the empty card).
    static func big(due: GoalMath.Due, today: DayKey) -> Big? {
        guard let day = due.due else { return nil }
        let left = day.days(since: today)
        return left >= 0 ? Big(number: left, words: left == 1 ? "day left" : "days left")
            : Big(number: -left, words: left == -1 ? "day overdue" : "days overdue")
    }

    /// What the face says, for VoiceOver (the title is the card's label).
    func spoken(today: DayKey) -> String {
        var parts: [String] = []
        if won, let reachedAt { parts.append("Reached \(GoalWords.reachedOn(reachedAt, today: today))") } else if !empty { parts.append(GoalWords.dueLong(due, today: today)) }
        if let big { parts.append("\(GoalWords.number(big.number)) \(big.words)") }
        if !notes.isEmpty { parts.append(notes) }
        parts.append(inWeeks > 0 ? "\(GoalWords.number(inWeeks)) \(weeks.count == 1 ? "done in 1 week" : "done in \(weeks.count) weeks")" : "Nothing done yet")
        if ai { parts.append("AI") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Inks

/// The colors a face is drawn in: on the card's white paper (dark gray in dark mode), or on the black material of a goal
/// reached (light gray in dark mode, where everything turns over).
struct GoalInks: Equatable {
    var ink: Color
    var ink2: Color
    var ink3: Color
    /// The line the week's bars stand on.
    var well: Color

    static func of(won: Bool, dark: Bool) -> GoalInks {
        guard won else { return GoalInks(ink: .ink, ink2: .ink2, ink3: .ink3, well: dark ? .line2 : .line) }
        return GoalInks(ink: Tokens.materialInk.color, ink2: Tokens.materialInk2.color, ink3: Tokens.materialInk3.color,
                        well: Tokens.materialWell.color)
    }
}

extension EnvironmentValues {
    @Entry var goalInks = GoalInks.of(won: false, dark: false)
}

// MARK: - The card

/// A goal's card: its face on white paper (dark gray in dark mode), or on the black material once the goal is reached.
struct GoalCardShell<Content: View>: View {
    let won: Bool
    var shadow = true
    /// Lifted off the page (the open goal's cover, a card the keyboard is on); otherwise it lies flat, a hairline and a
    /// soft shadow, as a card at rest on the grid.
    var lifted = true
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        content
            .environment(\.goalInks, .of(won: won, dark: scheme == .dark))
            .frame(width: GoalCardSize.width, height: GoalCardSize.height)
            .background {
                if won { GoalMaterial() } else { Color.elevated }
            }
            .clipShape(shape)
            .elevation(!shadow ? GoalMaterial.none : won ? Tokens.Shadow.material : lifted ? Tokens.Shadow.float : Tokens.Shadow.sheet, in: shape)
    }
}

/// A card on the grid or in the row: the face at the grid's even sizes, and while its goal is being reached, the ink
/// rising through it (or, as it comes back from the shelf, draining from it).
struct GoalCard: View {
    let model: GoalFaceModel
    /// The weeks open what was done.
    var chevron = false
    /// Lifted off the page (the keyboard is on it); at rest it lies flat.
    var lifted = false
    /// true while ink rises through the card, false while it drains; nil otherwise.
    var wash: Bool?
    /// The face the ink uncovers: the goal reached.
    var washed: GoalFaceModel?
    /// How long the ink stays full before it drains (while the card comes back to its place).
    var drainAfter: Double = 0

    var body: some View {
        GoalCardShell(won: model.won, lifted: lifted) {
            GoalFace(model: model, even: true, chevron: chevron)
        }
        .overlay {
            if let wash, let washed {
                GoalWash(on: wash, delay: drainAfter) {
                    GoalCardShell(won: true, shadow: false) {
                        GoalFace(model: washed, even: true, chevron: chevron)
                    }
                }
            }
        }
        .offset(y: lifted ? -3 : 0)
        .animation(Motion.out(Tokens.Motion.base), value: lifted)
    }
}

// MARK: - The tile

/// A goal reached, on the shelf (`Tile` on the web): its card folded down to a tile of the same material, with what the
/// card says first (✓ Reached, the day), the goal on two lines at most, and the steps done. `k`: the grid's card size,
/// which the tile's side room and corners follow.
struct GoalTile: View {
    let model: GoalFaceModel
    var k: CGFloat = 1
    /// Lifted off the shelf (the keyboard is on it).
    var lifted = false
    @Environment(TodayClock.self) private var clock
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .title3) private var titleSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption2) private var small: CGFloat = 11

    var body: some View {
        let inks = GoalInks.of(won: true, dark: scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card * k, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                        .font(.system(size: small * 0.8, weight: .semibold))
                    Text("Reached")
                }
                .foregroundStyle(inks.ink)
                Spacer(minLength: 0)
                if let reachedAt = model.reachedAt {
                    Text(GoalWords.reachedOn(reachedAt, today: clock.today))
                        .monospacedDigit()
                }
            }
            .font(.system(size: small, weight: .medium))
            .tracking(0.2)
            .foregroundStyle(inks.ink2)
            .lineLimit(1)
            Text(model.title)
                .font(.system(size: titleSize, weight: .light))
                .tracking(-0.025 * titleSize)
                .foregroundStyle(inks.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            Spacer(minLength: 8)
            GoalFace.caption(model, inks: inks)
                .font(.system(size: small, weight: .medium))
                .foregroundStyle(inks.ink2)
                .lineLimit(1)
        }
        .padding(EdgeInsets(top: 15, leading: 26 * k, bottom: 14, trailing: 24 * k))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { GoalMaterial() }
        .clipShape(shape)
        .elevation(Tokens.Shadow.tile, in: shape)
        .offset(y: lifted ? -3 : 0)
        .animation(Motion.out(Tokens.Motion.base), value: lifted)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - The face

/// The face of a goal: Goal or Reached and by when; what it is and why; the large number; a bar a week. The same face
/// is a card in the deck, the cover of the open goal, and the ink that rises through a card when its goal is reached.
struct GoalFace: View {
    enum Mode {
        /// On a card: the title and the note take the largest sizes that fit.
        case card
        /// The cover of the open goal on iPad: a card whose title is written in.
        case cover
        /// At the top of the open goal on iPhone: as tall as it is, the title written in, no note.
        case flow
    }

    let model: GoalFaceModel
    var mode: Mode = .card
    /// On the grid: every card's title at 24 and its note at 14, three lines of each at most, so the lines of a row of
    /// cards meet (the rest is in the open goal). Otherwise the largest sizes that fit.
    var even = false
    var showsBig = true
    var chevron = false
    /// The title, written in (cover, flow).
    var title: Binding<String>?
    var titleFocus: FocusState<GoalSheetField?>.Binding?
    var onTitleReturn: () -> Void = {}

    @Environment(\.goalInks) private var inks
    @Environment(TodayClock.self) private var clock

    /// The title's sizes, largest first, each with the note's beside it: the first pair that fits the card is used.
    static let ladder: [(title: CGFloat, notes: CGFloat)] = [(30, 15), (27, 15), (27, 14), (24, 14), (24, 13), (21, 13), (21, 12), (19, 12), (17, 12), (16, 11)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            meta
            switch mode {
            case .card:
                Group { if even { evenWords } else { fitted } }
                    .padding(.top, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
            case .cover:
                VStack(alignment: .leading, spacing: 11) {
                    titleField
                    if !model.notes.isEmpty {
                        Text(model.notes)
                            .font(.system(size: 15))
                            .lineSpacing(5)
                            .foregroundStyle(inks.ink2)
                    }
                }
                .padding(.top, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            case .flow:
                titleField
                    .padding(.top, 20)
            }
            if let big = model.big {
                bigNumber(big)
                    .padding(.top, mode == .flow ? 18 : 0)
                    .opacity(showsBig ? 1 : 0)
                    .animation(.easeOut(duration: 0.3), value: showsBig)
            }
            weeks
                .padding(.top, 22)
                .padding(.bottom, 6)
        }
        .padding(mode == .flow ? EdgeInsets() : EdgeInsets(top: 24, leading: 26, bottom: 20, trailing: 24))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Parts

    private var meta: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                if model.won {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .semibold))
                }
                Text(model.won ? "Reached" : "Goal")
            }
            .foregroundStyle(model.won ? inks.ink : inks.ink2)
            Spacer(minLength: 0)
            Text(model.won && model.reachedAt != nil ? GoalWords.reachedOn(model.reachedAt!, today: clock.today) : GoalWords.dueShort(model.due, today: clock.today))
                .monospacedDigit()
        }
        .font(.system(.caption, weight: .medium))
        .tracking(0.2)
        .foregroundStyle(inks.ink2)
        .lineLimit(1)
        .accessibilityHidden(title == nil)
    }

    /// The title and the note at the largest sizes at which both fit; at the smallest, what doesn't fit is cut off.
    private var fitted: some View {
        ViewThatFits(in: .vertical) {
            ForEach(Self.ladder.indices, id: \.self) { i in
                let size = Self.ladder[i]
                let last = i == Self.ladder.count - 1
                VStack(alignment: .leading, spacing: 11) {
                    Text(model.empty ? "What do you want to reach?" : model.title)
                        .font(.system(size: size.title, weight: size.title <= 21 ? .regular : .light))
                        .tracking(-0.03 * size.title)
                        .foregroundStyle(model.empty ? inks.ink3 : inks.ink)
                        .fixedSize(horizontal: false, vertical: !last)
                    if !model.notes.isEmpty {
                        Text(model.notes)
                            .font(.system(size: size.notes))
                            .lineSpacing((size.notes * 1.5).rounded() - size.notes * 1.2)
                            .foregroundStyle(inks.ink2)
                            .fixedSize(horizontal: false, vertical: !last)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The grid's sizes: the title at 24, the note at 14, three lines of each at most, then "…".
    private var evenWords: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(model.empty ? "What do you want to reach?" : model.title)
                .font(.system(size: 24, weight: .light))
                .tracking(-0.72)
                .foregroundStyle(model.empty ? inks.ink3 : inks.ink)
                .lineLimit(3)
            if !model.notes.isEmpty {
                Text(model.notes)
                    .font(.system(size: 14))
                    .lineSpacing(21 - 14 * 1.2)
                    .foregroundStyle(inks.ink2)
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var titleField: some View {
        if let title {
            TitleField("Goal", text: title, prompt: Text("What do you want to reach?").foregroundStyle(inks.ink3), onReturn: onTitleReturn)
                .font(.system(size: 26, weight: .light))
                .tracking(-0.78)
                .foregroundStyle(inks.ink)
                .tint(inks.ink)
                .modifier(TitleFocus(focus: titleFocus))
                .accessibilityIdentifier("goal.title")
        }
    }

    private func bigNumber(_ big: GoalFaceModel.Big) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            // A thousand days and more: smaller, to keep to the card.
            let size: CGFloat = big.number >= 1000 ? 58 : 76
            Text(GoalWords.number(big.number))
                .font(.system(size: size, weight: .thin))
                .tracking(-0.055 * size)
                .monospacedDigit()
                .foregroundStyle(inks.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(big.words)
                .font(.system(.footnote))
                .foregroundStyle(inks.ink2)
                .fixedSize()
        }
        .frame(height: 78)
        .padding(.leading, -3)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
    }

    private var weeks: some View {
        VStack(alignment: .leading, spacing: 9) {
            GoalWeekBars(id: model.id, weeks: model.weeks)
            HStack(spacing: 8) {
                caption
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.ai {
                    HStack(spacing: 3) {
                        Image(systemName: Icon.agent)
                            .font(.system(size: 11, weight: .medium))
                        Text("AI")
                    }
                    .foregroundStyle(inks.ink)
                }
                if chevron {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(inks.ink3)
                }
            }
            .font(.system(.caption, weight: .medium))
            .foregroundStyle(inks.ink2)
        }
    }

    private var caption: Text { Self.caption(model, inks: inks) }

    /// "18 done in 12 weeks" (the number in the ink), or "Nothing done yet": under a card's weeks, at a tile's foot.
    static func caption(_ model: GoalFaceModel, inks: GoalInks) -> Text {
        guard model.inWeeks > 0 else { return Text("Nothing done yet") }
        let count = Text(GoalWords.number(model.inWeeks)).fontWeight(.semibold).foregroundStyle(inks.ink).monospacedDigit()
        let n = model.weeks.count
        return Text("\(count) \(n == 1 ? "done in 1 week" : "done in \(n) weeks")")
    }
}

/// The fields of the open goal that take the keyboard.
enum GoalSheetField: Hashable {
    case title, notes, step
}

private struct TitleFocus: ViewModifier {
    let focus: FocusState<GoalSheetField?>.Binding?

    func body(content: Content) -> some View {
        if let focus { content.focused(focus, equals: .title) } else { content }
    }
}

// MARK: - The weeks

/// A bar a week, twelve at most, oldest first: as tall as the week's steps done (full at three), this week in gray, a
/// week with nothing done a stub on the line they stand on. A week that filled since the card was last on screen is seen
/// filling, a beat after it appears.
struct GoalWeekBars: View {
    let id: String
    let weeks: [GoalMath.Week]
    @Environment(\.goalInks) private var inks
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: [Double]?

    init(id: String, weeks: [GoalMath.Week]) {
        self.id = id
        self.weeks = weeks
        _shown = State(initialValue: GoalFills.seen[id])
    }

    private var fills: [Double] {
        weeks.map { Double(min($0.done, GoalMath.weekSteps)) / Double(GoalMath.weekSteps) }
    }

    var body: some View {
        let now = fills
        let drawn = shown.flatMap { $0.count == now.count ? $0 : nil } ?? now
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(drawn.indices, id: \.self) { i in
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                    .fill(i == drawn.count - 1 ? inks.ink3 : inks.ink)
                    .frame(width: 15, height: max(2, drawn[i] * 30))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .bottomLeading)
        .background(alignment: .bottom) {
            Rectangle().fill(inks.well).frame(height: 1)
        }
        .accessibilityHidden(true)
        .task(id: now) {
            let before = GoalFills.seen[id]
            GoalFills.seen[id] = now
            guard let before, before.count == now.count, before != now, !reduceMotion else {
                shown = now
                return
            }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.out(Tokens.Motion.data)) { shown = now }
        }
    }
}

/// How full each goal's weeks were when last drawn.
@MainActor
enum GoalFills {
    static var seen: [String: [Double]] = [:]
}

// MARK: - The reached material

/// The black material of a goal reached: a dark gradient, a soft light from the top right corner, and grain you can
/// barely see. In dark mode it turns over: light gray, lit the same way.
struct GoalMaterial: View {
    static let none = ThemeShadow(light: [], dark: [])

    var body: some View {
        let base = Gradient(stops: [.init(color: Tokens.materialTop.color, location: 0), .init(color: Tokens.material.color, location: 0.6),
                                    .init(color: Tokens.materialBottom.color, location: 1)])
        let lightColor = Tokens.materialLight.color
        let light = Gradient(stops: [.init(color: lightColor, location: 0), .init(color: lightColor.opacity(0.47), location: 0.26),
                                     .init(color: lightColor.opacity(0), location: 0.66)])
        let grain = GoalGrain.tile
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            // `linear-gradient(165deg, …)`: the line through the middle at 165°, as long as the box needs.
            let angle = 165.0 * .pi / 180
            let dx = sin(angle), dy = -cos(angle)
            let half = (abs(size.width * dx) + abs(size.height * dy)) / 2
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            ctx.fill(Path(rect), with: .linearGradient(base, startPoint: CGPoint(x: mid.x - dx * half, y: mid.y - dy * half),
                                                       endPoint: CGPoint(x: mid.x + dx * half, y: mid.y + dy * half)))
            // `radial-gradient(130% 100% at 100% 0%, …)`: an ellipse around the top right corner.
            var lit = ctx
            lit.translateBy(x: size.width, y: 0)
            lit.scaleBy(x: 1.3 * size.width / max(size.height, 1), y: 1)
            lit.fill(Path(CGRect(x: -4 * size.height, y: -4 * size.height, width: 8 * size.height, height: 8 * size.height)),
                     with: .radialGradient(light, center: .zero, startRadius: 0, endRadius: size.height))
            if let grain { ctx.fill(Path(rect), with: .tiledImage(grain)) }
        }
        .accessibilityHidden(true)
    }
}

/// The grain on the reached material, drawn once: 96 points of single pixels, half white and half black, most of them
/// clear and the rest at 4 to 12 %.
@MainActor
enum GoalGrain {
    static let tile: Image? = {
        let n = 192
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        // A fixed seed: the same grain on every card and every launch.
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in 0..<(n * n) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let roll = Double(seed >> 40) / Double(1 << 24)
            let alpha: UInt8 = roll < 0.52 ? 0 : roll < 0.93 ? 10 : roll < 0.99 ? 21 : 31
            let white = (seed >> 20) & 1 == 1
            let value = white ? alpha : 0 // premultiplied
            bytes[i * 4] = value
            bytes[i * 4 + 1] = value
            bytes[i * 4 + 2] = value
            bytes[i * 4 + 3] = alpha
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return Image(decorative: image, scale: 2)
    }()
}

// MARK: - Reaching

/// Ink rising through a card as its goal is reached (`on`), or draining from it as it is opened again: the reached face,
/// uncovered from the bottom up. Reduce Motion: it fades in or out.
struct GoalWash<Content: View>: View {
    let on: Bool
    /// Seconds before the ink starts to move.
    var delay: Double = 0
    @ViewBuilder let content: Content
    @State private var full: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(on: Bool, delay: Double = 0, @ViewBuilder content: () -> Content) {
        self.on = on
        self.delay = delay
        self.content = content()
        _full = State(initialValue: !on)
    }

    var body: some View {
        content
            .mask {
                Rectangle()
                    .scaleEffect(x: 1, y: full || reduceMotion ? 1 : 0.0001, anchor: .bottom)
                    .opacity(reduceMotion && !full ? 0 : 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                let motion: Animation = reduceMotion ? .easeOut(duration: Tokens.Motion.move)
                    : on ? .timingCurve(0.22, 0.7, 0.2, 1, duration: 1.05) : .timingCurve(0.45, 0, 0.2, 1, duration: 0.8)
                withAnimation(motion.delay(reduceMotion ? 0 : delay)) { full = on }
            }
    }
}
