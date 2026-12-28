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
    /// A tick a day: its days, in place of its weeks.
    var run: RunFace?
    /// Its ring has just been tapped, and is full before the ink gets there.
    var ringing = false

    /// The card of a goal still to be written: "What do you want to reach?"
    static func empty(today: DayKey) -> GoalFaceModel {
        let none = GoalMath.Progress.none(today: today)
        return GoalFaceModel(id: "new", title: "", notes: "", due: .noRush, ai: false, reachedAt: nil, won: false, empty: true,
                             weeks: none.weeks, inWeeks: 0, big: nil)
    }

    /// A goal's face; `draft` puts what is being written on it (the open goal's cover).
    init(goal: Goal?, draft: GoalDraft? = nil, progress: GoalMath.Progress, today: DayKey, aiOffered: Bool, won: Bool, run: RunFace? = nil) {
        let due = draft?.due ?? goal.map(GoalMath.Due.init(of:)) ?? .noRush
        self.init(id: goal?.id ?? "new", title: draft?.title ?? goal?.title ?? "", notes: draft?.notes ?? goal?.notes ?? "", due: due,
                  ai: aiOffered && (draft?.ai ?? goal?.ai ?? false), reachedAt: goal?.reachedAt, won: won, empty: false,
                  weeks: progress.weeks, inWeeks: progress.inWeeks, big: won ? nil : run.map(Self.big) ?? Self.big(due: due, today: today))
        self.run = won ? nil : run
    }

    /// "12 of 30 days"; "30 days" before the first of them.
    static func big(_ run: RunFace) -> Big {
        run.done == 0 ? Big(number: run.count, words: trn(run.count, "day", "days"))
            : Big(number: run.done, words: trn(run.count, "of {n} day", "of {n} days"))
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
        return left >= 0 ? Big(number: left, words: trn(left, "day left", "days left"))
            : Big(number: -left, words: trn(-left, "day overdue", "days overdue"))
    }

    /// "{count} done in 12 weeks", with the place for the count still open.
    static func doneWords(_ done: Int, weeks: Int) -> String { trn(weeks, "{count} done in {n} week", "{count} done in {n} weeks") }

    /// What the face says, for VoiceOver (the title is the card's label).
    func spoken(today: DayKey) -> String {
        var parts: [String] = []
        if won, let reachedAt { parts.append(tr("Reached {date}", ["date": GoalWords.reachedOn(reachedAt, today: today)])) } else if let run { parts.append(RunWords.days(run.days)) } else if !empty { parts.append(GoalWords.dueLong(due, today: today)) }
        if let big { parts.append("\(GoalWords.number(big.number)) \(big.words)") }
        if !notes.isEmpty { parts.append(notes) }
        if let run {
            if let today = run.today { parts.append(today ? tr("Done today") : tr("Today’s is still to do")) }
        } else {
            parts.append(inWeeks > 0 ? Self.doneWords(inWeeks, weeks: weeks.count).replacingOccurrences(of: "{count}", with: GoalWords.number(inWeeks)) : tr("Nothing done yet"))
        }
        if ai, run == nil { parts.append("AI") }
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
        // (On graphite, which is much the same in both themes.)
        return GoalInks(ink: .white, ink2: .white.opacity(0.72), ink3: .white.opacity(0.5), well: .white.opacity(0.18))
    }
}

extension EnvironmentValues {
    @Entry var goalInks = GoalInks.of(won: false, dark: false)
    /// How tall a goal's card is before it is scaled (lower on a short iPhone: `GoalsScreen.cardHeight`).
    @Entry var goalCardHeight: CGFloat = GoalCardSize.height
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
    @Environment(\.goalCardHeight) private var height

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        content
            .environment(\.goalInks, .of(won: won, dark: scheme == .dark))
            .frame(width: GoalCardSize.width, height: height)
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
                        .font(.icon(small * 0.8))
                    Text(tr("Reached"))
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
    /// The title is there to be read, not to be written on.
    var reads = false
    /// What the goal is about, written in right under its title (flow), as it stands on the card.
    var words: AnyView?
    /// (A goal still being written has no weeks yet; and how many days it has is said where they are chosen.)
    var hasWeeks = true
    var counts = true
    /// Today is ticked right here (the open goal on iPad; on a card the page has its own button over it).
    var onToday: (() -> Void)?

    @Environment(\.goalInks) private var inks
    @Environment(TodayClock.self) private var clock
    @Environment(\.goalCardHeight) private var height

    /// The title's sizes, largest first, each with the note's beside it: the first pair that fits the card is used.
    static let ladder: [(title: CGFloat, notes: CGFloat)] = [(30, 15), (27, 15), (27, 14), (24, 14), (24, 13), (21, 13), (21, 12), (19, 12), (17, 12), (16, 11)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // (Open, the end of its road says when.)
            if words == nil { meta }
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
                    .padding(.top, words == nil ? 20 : 0)
                if let words { words.padding(.top, 9) }
            }
            if let big = model.big, !tightRun, counts {
                bigNumber(big)
                    .padding(.top, mode == .flow ? 28 : 0)
                    .opacity(showsBig ? 1 : 0)
                    .animation(.easeOut(duration: 0.3), value: showsBig)
            } else if mode == .flow, counts, !model.won, model.run == nil {
                // (The number's place is there without a date as well: as one is picked, nothing moves under the finger.)
                unhurried.padding(.top, 28)
            }
            if let run = model.run {
                if mode != .flow {
                    RunDots(run: run, ink: inks.ink)
                        .frame(maxWidth: .infinity, maxHeight: 74, alignment: .topLeading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                    Group {
                        if let onToday, run.today != nil {
                            Button(action: onToday) { RunToday(run: run).contentShape(Rectangle()) }
                                .buttonStyle(PressableStyle())
                                .accessibilityIdentifier("goal.today")
                        } else {
                            RunToday(run: run)
                        }
                    }
                    .padding(EdgeInsets(top: 12, leading: -12, bottom: -6, trailing: -10))
                }
            } else if hasWeeks {
                weeks
                    .padding(.top, 22)
                    .padding(.bottom, 6)
            }
        }
        .padding(mode == .flow ? EdgeInsets() : EdgeInsets(top: 24, leading: 26, bottom: 20, trailing: 24))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Parts

    private var meta: some View {
        HStack(spacing: 12) {
            if mode == .card, !model.empty {
                // (A goal's own ring, as a task has its box, open until it is reached: the web's.)
                if let run = model.run {
                    // (Its days are ticked at its foot.)
                    Text(tightRun ? model.big.map { "\(GoalWords.number($0.number)) \($0.words)" } ?? "" : RunWords.days(run.days))
                } else {
                    HStack(spacing: 8) {
                        GoalCheck(full: model.won || model.ringing, disc: inks.ink, tick: model.won ? GoalMaterial.graphite.color : .elevated)
                            .padding(.vertical, -4)
                        if model.won { Text(tr("Reached")).foregroundStyle(inks.ink) }
                    }
                }
            } else {
                HStack(spacing: 5) {
                    if model.won {
                        Image(systemName: "checkmark")
                            .font(.icon(9))
                    }
                    Text(model.won ? tr("Reached") : tr("Goal"))
                }
                .foregroundStyle(model.won ? inks.ink : inks.ink2)
            }
            Spacer(minLength: 0)
            Text(model.won && model.reachedAt != nil ? GoalWords.reachedOn(model.reachedAt!, today: clock.today)
                : model.run.flatMap(\.ends).map { RunWords.until($0, today: clock.today, short: true) } ?? GoalWords.dueShort(model.due, today: clock.today))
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
                    Text(model.empty ? tr("What do you want to reach?") : model.title)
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
            Text(model.empty ? tr("What do you want to reach?") : model.title)
                .font(.system(size: 24, weight: .regular))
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
        if let title, reads {
            Text(title.wrappedValue)
                .font(.system(size: 24, weight: .regular))
                .tracking(-0.72)
                .foregroundStyle(inks.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("goal.name")
        } else if let title {
            // (As it is on the card this grew out of.)
            TitleField(tr("Goal"), text: title, prompt: Text(tr("What do you want to reach?")).foregroundStyle(inks.ink3), tracking: -0.72, onReturn: onTitleReturn)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(inks.ink)
                .tint(inks.ink)
                .modifier(TitleFocus(focus: titleFocus))
                .accessibilityIdentifier("goal.title")
        }
    }

    /// A small phone's card has no room for the large number over its days: how many are done stands at the top then.
    private var tightRun: Bool { model.run != nil && mode != .flow && height < 380 }

    private func bigNumber(_ big: GoalFaceModel.Big) -> some View {
        // A thousand days and more: smaller, to keep to the card.
        let size: CGFloat = big.number >= 1000 ? 58 : 76, close = -0.055 * size
        return HStack(alignment: .firstTextBaseline, spacing: 9 + close) {
            Text.figures(GoalWords.number(big.number), close: close)
                .font(.system(size: size, weight: .light))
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

    /// Where there is no day to count to.
    private var unhurried: some View {
        Text(GoalWords.dueLong(.noRush, today: clock.today))
            .font(.system(size: 40, weight: .light))
            .tracking(-1.2)
            .foregroundStyle(inks.ink3)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, minHeight: 78, maxHeight: 78, alignment: .bottomLeading)
            .padding(.bottom, 2)
    }

    private var weeks: some View {
        VStack(alignment: .leading, spacing: 9) {
            GoalWeekBars(id: model.id, weeks: model.weeks, spread: words != nil)
            HStack(spacing: 8) {
                caption
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // (Where its road is under this, the switch at the foot says so.)
                if model.ai, words == nil {
                    HStack(spacing: 3) {
                        Spark(size: 11)
                        Text("AI")
                    }
                    .foregroundStyle(inks.ink)
                }
                if chevron {
                    Image(systemName: "chevron.down")
                        .font(.icon(10))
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
        guard model.inWeeks > 0 else { return Text(tr("Nothing done yet")) }
        let count = Text(GoalWords.number(model.inWeeks)).fontWeight(.semibold).foregroundStyle(inks.ink).monospacedDigit()
        return Text(GoalFaceModel.doneWords(model.inWeeks, weeks: model.weeks.count), placing: ["count": count])
    }
}

/// The ring at a card's head: where it stands on the card, for the button over it.
enum GoalRing {
    static let size: CGFloat = 20
    static let center = CGPoint(x: 26 + size / 2, y: 24 + 8)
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
    /// The twelve weeks take all of the width there is.
    let spread: Bool
    @Environment(\.goalInks) private var inks
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: [Double]?

    init(id: String, weeks: [GoalMath.Week], spread: Bool = false) {
        self.id = id
        self.weeks = weeks
        self.spread = spread
        _shown = State(initialValue: GoalFills.seen[id])
    }

    private var fills: [Double] {
        weeks.map { Double(min($0.done, GoalMath.weekSteps)) / Double(GoalMath.weekSteps) }
    }

    var body: some View {
        let now = fills
        let drawn = shown.flatMap { $0.count == now.count ? $0 : nil } ?? now
        HStack(alignment: .bottom, spacing: spread ? 0 : 4) {
            ForEach(drawn.indices, id: \.self) { i in
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                    .fill(i == drawn.count - 1 ? inks.ink3 : inks.ink)
                    .frame(width: spread ? 20 : 15, height: max(2, drawn[i] * 30))
                if spread, i < GoalMath.weeks - 1 { Spacer(minLength: 0) }
            }
            if spread {
                ForEach(0..<max(0, GoalMath.weeks - drawn.count), id: \.self) { i in
                    Color.clear.frame(width: 20, height: 1)
                    if i < GoalMath.weeks - drawn.count - 1 { Spacer(minLength: 0) }
                }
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

/// What a goal reached is made of: neither black nor white, one plain gray, much the same in both themes.
struct GoalMaterial: View {
    static let none = ThemeShadow(light: [], dark: [])
    static let graphite = ThemeColor(light: RGBA(hex: 0x353535), dark: RGBA(hex: 0x303030))

    var body: some View { Self.graphite.color }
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
