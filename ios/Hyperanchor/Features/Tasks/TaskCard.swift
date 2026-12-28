import SwiftUI
import UIKit

// A task as a card, black and white, wherever tasks are listed (the web's `CARD` and `face`): its box, its words, the
// goal it leads to as a gray word, and its size as a small tag at its right end, which is also the way to change it.

/// The measures of a task's card. Closed it is one calm line (its parts wait until it is opened); what is done lies together on
/// a gray shelf.
enum TaskCard {
    static let radius: CGFloat = Card.radius
    /// Between two cards.
    static let gap: CGFloat = 6
    /// From the screen's edges on iPhone, where the bars stand too (on iPad the cards fill the page's column).
    static let margin: CGFloat = 16
    /// From the screen's edges to a card's box, and to the marks of the rows without a card that line up with it.
    static let mark = margin + 12
    /// A task's box, and the column it stands in.
    static let box: CGFloat = 18
    static let column: CGFloat = 30
    /// And to a task's words.
    static let words = mark + column
    /// A card of one line.
    static let line: CGFloat = 50
    /// Over a title's words in their 22-point line (`TaskLine`): a field that edits them starts as far down.
    static let lead: CGFloat = 4 / 3
    /// On the shelf of what is done: how high a line is, and how far the shelf reaches past the first and the last.
    static let doneLine: CGFloat = 42
    static let shelf: CGFloat = 4
}

/// Where a line stands among those that lie together.
struct ShelfPlace: Hashable {
    let first: Bool
    let last: Bool
}

/// How a task's card looks: an open task is a white card with a pale edge; a finished one has sunk into the page
/// (filled, no edge); a picked one is a shade darker with a firm edge.
struct TaskCardFace: View {
    let done: Bool
    let picked: Bool
    var radius: CGFloat = TaskCard.radius
    /// An open card's own color: the page's, or a window's where it lies in one.
    var fill: Color = .surface
    /// What is done lies together on one gray shelf, and this is the piece of it under this task.
    var shelf: ShelfPlace?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let shelf { Shelf(place: shelf).fill(.canvas) }
            if picked {
                // (Off the shelf it comes up as paper: gray on gray would hardly be seen.)
                shape.fill(shelf == nil ? Color.surface3 : .elevated).strokeBorder(.ink4, lineWidth: 1)
            } else if shelf == nil {
                if done { shape.fill(.canvas) } else { shape.fill(fill).strokeBorder(.line, lineWidth: 1) }
            }
        }
        .accessibilityHidden(true)
    }

    /// One row's piece of it, round at the group's ends; it reaches a little past the first task and the last.
    private struct Shelf: Shape {
        let place: ShelfPlace

        func path(in rect: CGRect) -> Path {
            let top = place.first ? TaskCard.shelf : 0, bottom = place.last ? TaskCard.shelf : 0
            // (a hair into the next piece, so no line shows between the two)
            let piece = CGRect(x: rect.minX, y: rect.minY - top, width: rect.width, height: rect.height + top + bottom + (place.last ? 0 : 0.5))
            let r = TaskCard.radius
            return UnevenRoundedRectangle(topLeadingRadius: place.first ? r : 0, bottomLeadingRadius: place.last ? r : 0,
                                          bottomTrailingRadius: place.last ? r : 0, topTrailingRadius: place.first ? r : 0, style: .continuous).path(in: piece)
        }
    }
}

extension View {
    /// A card as a row of a list: 6 points between cards, 16 from the screen's edges on iPhone (none in iPad's column),
    /// no separator, the page itself behind it.
    func cardRow(wide: Bool, top: CGFloat = TaskCard.gap / 2, bottom: CGFloat = TaskCard.gap / 2) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: wide ? 0 : TaskCard.margin, bottom: bottom, trailing: wide ? 0 : TaskCard.margin))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// The long press lifts the card as it is drawn (rounded), not a rectangle around it.
    func cardShape(radius: CGFloat = TaskCard.radius) -> some View {
        contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(.dragPreview, RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Growing and shrinking

/// A card of a list grows and shrinks around what stands in it: a task picked, its parts unfolded, a goal tied. The
/// words take their new places at once, from the top, and the card's edge uncovers them or closes over them, with the
/// rows below moving along (with Reduce Motion the card is its new size at once). A List takes a row's new height in one
/// step unless the row works it out for every frame. A card the person opens (`Router.openedCard`) takes the list along
/// where it would grow under the bar.
struct GrowingCard: ViewModifier {
    let task: String

    @Environment(Router.self) private var router
    /// What stands in the card, as tall as it is.
    @State private var height: CGFloat?
    /// It isn't as tall as it came: the list is told of each new height.
    @State private var grown = false

    func body(content: Content) -> some View {
        Grown(height: height, told: grown, inView: router.openedCard == task, content: content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { now in
                guard height != nil else { return height = now }
                grown = true
                withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : Motion.out(Tokens.Motion.base)) {
                    height = now
                } completion: {
                    if router.openedCard == task { router.openedCard = nil }
                }
            })
    }

    private struct Grown<Words: View>: View, Animatable {
        var height: CGFloat?
        let told: Bool
        let inView: Bool
        let content: Words

        nonisolated var animatableData: CGFloat {
            get { height ?? 0 }
            set { if height != nil { height = newValue } }
        }

        var body: some View {
            content
                .frame(height: height, alignment: .top)
                .clipped()
                .background { if told, let height { RowMeasure(height: height, inView: inView) } }
        }
    }
}

/// Words a card grows for come up along with it. In the card's first frame they would show cut in two by its edge, and stay
/// so for as long as the keyboard takes to load. `there`: they stood in the card already.
struct ComesWithCard: ViewModifier {
    @State private var shown: Bool

    init(there: Bool) { _shown = State(initialValue: there || UIAccessibility.isReduceMotionEnabled) }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .task {
                guard !shown else { return }
                await NextFrame.drawn()
                withAnimation(Motion.out(Tokens.Motion.base)) { shown = true }
            }
    }
}

/// Has the list measure the row it stands in again, each time the row is a new height. By itself a List looks again only
/// at the rows it opened with: one that came in by scrolling it would leave as it was until the row had done growing.
struct RowMeasure: UIViewRepresentable {
    let height: CGFloat
    /// The list moves along as the row grows, so its end stays in view: a card opened near the bottom would lie half
    /// under the bar, Split with it. It stays clear of the fade over the bar, and its top never leaves the screen.
    var inView = false

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.inView = inView
        probe.height = height
    }

    final class Probe: UIView {
        /// What the fade over the bar covers (`ComposerBar`).
        private static let fade: CGFloat = 24

        var inView = false
        var height: CGFloat = 0 {
            didSet { if height != oldValue { tell() } }
        }

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { tell() }
        }

        private func tell() {
            var above = superview
            while let one = above, !(one is UICollectionViewCell) { above = one.superview }
            guard let row = above else { return }
            UIView.performWithoutAnimation {
                row.invalidateIntrinsicContentSize()
                if inView, let list = row.superview as? UICollectionView { follow(row, in: list) }
                KeyboardRide.shared.grew(row, to: height + TaskCard.gap)
            }
        }

        private func follow(_ row: UIView, in list: UICollectionView) {
            let inset = list.adjustedContentInset
            let end = row.frame.minY + height + TaskCard.gap + Self.fade - (list.bounds.height - inset.bottom)
            let place = min(end, row.frame.minY - inset.top)
            if place > list.contentOffset.y { list.contentOffset.y = place }
        }
    }
}

// MARK: - The size tag

/// A task's size as a small tag, XS to XXL (the web's `SizeTag`): one width for all, so the tags stand in one column.
/// A finished task's is quiet, and so is the dash of a task nobody has sized yet.
struct SizeTag: View {
    let size: TaskSize?
    var done = false

    /// Grows a little with the text size, every tag alike, so the column holds.
    @TextScale(relativeTo: .caption2) private var scale: CGFloat

    var body: some View {
        let k = min(scale, 1.4)
        Text(verbatim: size?.tag ?? "–")
            .font(.system(size: 10.5 * k, weight: .semibold))
            .tracking(0.21 * k)
            .monospacedDigit()
            .foregroundStyle(done || size == nil ? DayInk.quiet : DayInk(.ink2))
            .lineLimit(1)
            .fixedSize()
            .frame(width: 32 * k, height: 18 * k)
            .overlay {
                RoundedRectangle(cornerRadius: 5 * k, style: .continuous).strokeBorder(.line2, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    /// What VoiceOver says for a task's size, in the web's words: "Size M: Some effort" (", Claude's guess" when
    /// Claude guessed it), or "Size: none".
    static func spoken(_ size: TaskSize?, guessed: Bool = false) -> String {
        guard let size else { return tr("Size: none") }
        return guessed ? tr("Size {size}: {word}, AI guess", ["size": size.tag, "word": size.word]) : tr("Size {size}: {word}", ["size": size.tag, "word": size.word])
    }

    /// What a size means, as the web's tag says it when pointed at: "Some effort, about an hour".
    static func tip(_ size: TaskSize) -> String { "\(size.word), \(size.time)" }
}

/// The tag at a task's right end, as a button: a tap opens the six sizes ("How big is it?"), the current one checked;
/// picking one changes it (Undo, ⌘Z or a shake, takes it back). A size Claude guessed says so under the sizes. The tag
/// answers in a 44-point square. With a pointer (iPad) it says what its size means, as the web's tag does when pointed at.
struct SizeButton: View {
    let task: TaskItem
    /// Height of the column it stands in (the row's first line).
    var height: CGFloat = 44
    let pick: (TaskSize) -> Void

    var body: some View {
        Menu {
            SizeOptions(current: task.size, pick: pick, footer: SizeOptions.footer(task))
        } label: {
            SizeTag(size: task.size, done: task.done)
                .frame(width: 44, height: height)
                .contentShape(Rectangle())
        }
        // XS to XXL top to bottom, as a size chart reads, wherever the menu opens.
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(task.size.map(SizeTag.tip) ?? tr("How big is it?"))
        .accessibilityLabel(SizeTag.spoken(task.size, guessed: SizeOptions.guessed(task)))
        .accessibilityHint(task.size == nil ? tr("Set it") : tr("Change"))
        .accessibilityIdentifier("task.size")
    }

    /// The tag shows where a task has a size, and on the task picked (to give it one); a list nobody has sized stays
    /// quiet, as on the web.
    static func shows(_ task: TaskItem, picked: Bool) -> Bool { task.size != nil || picked }
}

/// The six sizes, under "How big is it?": each its tag and word, its time under it, the current one checked.
struct SizeOptions: View {
    let current: TaskSize?
    let pick: (TaskSize) -> Void
    /// A sentence under the sizes: Claude's guess explained.
    var footer: String?
    /// "How big is it?" over them; not where the line that opened them says it.
    var asks = true

    /// The task's size is Claude's guess.
    static func guessed(_ task: TaskItem) -> Bool { task.size != nil && task.sizeBy == .ai }

    /// Under a task's sizes, where Claude guessed it.
    static func footer(_ task: TaskItem) -> String? { guessed(task) ? tr("AI guess. Your pick replaces it.") : nil }

    var body: some View {
        Section(asks ? tr("How big is it?") : "") {
            ForEach(TaskSize.allCases) { size in
                Toggle(isOn: Binding(get: { current == size }, set: { _ in pick(size) })) {
                    Label { Text(size.word) } icon: { Image(uiImage: SizeSign.image(size)) }
                    Text(size.time)
                }
                .accessibilityLabel(SizeTag.spoken(size))
            }
        }
        if let footer {
            Section {
                Text(footer)
            }
        }
    }
}

/// "Size" in a task's menu: its own sign is the tag the task has now, and the six are one level in, each with its tag, its word and its
/// time.
struct SizeMenu: View {
    let task: TaskItem
    let pick: (TaskSize) -> Void

    var body: some View {
        Menu {
            SizeOptions(current: task.size, pick: pick, footer: SizeOptions.footer(task), asks: false)
        } label: {
            Label { Text(tr("Size")) } icon: { Image(uiImage: SizeSign.image(task.size)) }
        }
        .menuOrder(.fixed)
        .accessibilityValue(task.size.map { "\($0.tag), \($0.word)" } ?? "")
    }
}

/// A size as a menu's sign: the task's own tag, its letters in a thin frame.
enum SizeSign {
    static func image(_ size: TaskSize?) -> UIImage {
        let words = NSAttributedString(string: size?.tag ?? "–", attributes: [.font: UIFont.systemFont(ofSize: 9.5, weight: .semibold), .kern: 0.1])
        let room = words.size(), all = CGSize(width: 25, height: 17)
        return UIGraphicsImageRenderer(size: all).image { context in
            words.draw(at: CGPoint(x: (all.width - room.width) / 2, y: (all.height - room.height) / 2))
            let frame = UIBezierPath(roundedRect: CGRect(origin: .zero, size: all).insetBy(dx: 0.6, dy: 0.6), cornerRadius: 4.6)
            frame.lineWidth = 1.2
            frame.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }
}

// MARK: - The words

/// A task's words: its title, its notes quietly beside it, and the name of the goal it leads to, in gray (the web's
/// row). On iPhone the goal's name has a line of its own under the title, which keeps the room it needs; on iPad it
/// stands at the line's end beside the size, at most 190 points, and the title gives way first. Notes give way before
/// either. Picked (`whole`), the title wraps and the notes follow under it. The largest text leaves the chip no room beside
/// the title: it stands under it there. A task left open on an earlier day says under its title which one (`planned`); on
/// iPhone its goal's name shares that line.
struct TaskLine: View {
    let title: String
    var notes = ""
    var goal: String?
    var done = false
    var whole = false
    /// The goal's name under the title (iPhone) rather than at the line's end (iPad).
    var goalBelow = false
    /// A tap on the goal's name leads to the goal. Nil: the name is a part of the row (on iPhone until the task is picked:
    /// the first tap anywhere on a card picks it, and doesn't leave the list).
    var openGoal: (() -> Void)?
    /// A tap on the task's own words, the same as on the row around them. They answer it themselves: SwiftUI gives a
    /// finger that lands near a small target to that target, so the goal's name and the chip would take the title's taps.
    var tap: (() -> Void)?
    /// A big task's offer or count, right after its title (the notes follow it).
    var chip: PartsChip?
    /// The task's id, where it may have been said just now (Speak): its words then come up under the stars.
    var said: String?
    /// The day it was planned for ("Wed, Nov 11"), among today's tasks.
    var planned: String?

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The title's line, as high as on the web: the box and the tag are centred on it.
    @ScaledMetric(relativeTo: .callout) private var line: CGFloat = 22

    var body: some View {
        TaskLineLayout(whole: whole, goalBelow: goalBelow, chipBelow: typeSize.isAccessibilitySize, line: line) {
            Text(title)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(done ? DayInk.quiet : DayInk(.ink))
                .lineLimit(whole ? nil : typeSize.isAccessibilitySize ? 3 : 1)
                .fixedSize(horizontal: false, vertical: whole)
                .arrives(said, .title(title))
                .modifier(OwnTap(action: tap))
                .layoutValue(key: TaskLineLayout.PartKey.self, value: .title)
            if let chip {
                chip.layoutValue(key: TaskLineLayout.PartKey.self, value: .chip)
            }
            if let planned {
                PlannedDay(words: planned)
                    .modifier(OwnTap(action: tap))
                    .layoutValue(key: TaskLineLayout.PartKey.self, value: .planned)
            }
            if !notes.isEmpty {
                Text(whole ? notes : notes.onOneLine)
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(whole ? DayInk(.ink2) : .quiet)
                    .lineLimit(whole ? nil : 1)
                    .fixedSize(horizontal: false, vertical: whole)
                    .arrives(said, .notes)
                    .modifier(OwnTap(action: tap))
                    .layoutValue(key: TaskLineLayout.PartKey.self, value: .notes)
            }
            if let goal {
                goalWord(goal)
                    .layoutValue(key: TaskLineLayout.PartKey.self, value: .goal)
            }
        }
        .multilineTextAlignment(.leading)
    }

    private func goalWord(_ goal: String) -> some View {
        Text(goal)
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(DayInk.quiet)
            .lineLimit(1)
            .contentShape(GoalReach())
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 5, style: .continuous).inset(by: -4))
            .onTapGesture { openGoal?() }
            .hoverEffect(.highlight)
            .help(tr("Goal: {title}", ["title": goal]))
            .allowsHitTesting(openGoal != nil)
    }
}

/// The day a task left open was planned for, small and gray under its title.
struct PlannedDay: View {
    let words: String

    /// From the foot of the title's line to these words, in the 16 points of their own line.
    nonisolated static let lead: CGFloat = 5 / 6

    var body: some View {
        Text(words)
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
            .lineLimit(1)
    }
}

/// Words that answer a tap themselves, the same as the row around them (see `TaskLine.tap`).
struct OwnTap: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content.contentShape(Rectangle().inset(by: -4)).onTapGesture(perform: action)
        } else {
            content
        }
    }
}

/// Where a tap on a goal's name under a title counts: a little past its words to the sides and below, hardly above
/// them, so a tap in the middle of a task, between its title and its goal, picks the task rather than leaving for the
/// goal.
struct GoalReach: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - 8, y: rect.minY - 2, width: rect.width + 16, height: rect.height + 10))
    }
}

/// How `TaskLine` shares its width (see there).
struct TaskLineLayout: Layout {
    enum Part { case title, notes, goal, chip, planned }

    struct PartKey: LayoutValueKey {
        static let defaultValue = Part.title
    }

    /// The widths each part gets; 0: it steps aside.
    struct Widths: Equatable {
        var title: CGFloat
        var notes: CGFloat
        var goal: CGFloat
    }

    var whole = false
    var goalBelow = false
    /// The chip on a line of its own under the title, rather than right after it.
    var chipBelow = false
    /// How high the title's first line is: its words stand in the middle of it.
    var line: CGFloat = 0
    var spacing: CGFloat = 10

    /// Notes narrower than this aren't worth showing.
    static let notesLeast: CGFloat = 48
    /// The goal's name at the line's end takes at most this (the web's 190 px).
    static let goalMost: CGFloat = 190
    /// Between the day under a title and the goal's name beside it.
    static let beside: CGFloat = 8

    /// What each part gets of `width`, given what each would take on one line (0: there is no such part).
    /// `chip`: a big task's offer or count, which follows the title wherever it ends (its room comes off the title's).
    static func widths(in width: CGFloat, title t: CGFloat, notes n: CGFloat, goal g: CGFloat, goalBelow: Bool = false,
                       whole: Bool = false, spacing: CGFloat = 10, chip c: CGFloat = 0) -> Widths {
        let goal = g > 0 ? min(g, goalBelow ? width : goalMost) : 0
        // The title's line: the whole width, less the goal's name where it stands at the end.
        let line = max(0, width - (goalBelow || goal == 0 ? 0 : goal + spacing))
        let chip = c > 0 ? c + spacing : 0
        if whole { return Widths(title: max(0, line - chip), notes: line, goal: goal) }
        let title = min(t, max(0, line - chip))
        let room = line - title - chip - spacing
        let notes = n > 0 && room >= notesLeast ? min(n, room) : 0
        return Widths(title: title, notes: notes, goal: goal)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let plan = plan(proposal.width, subviews)
        return CGSize(width: plan.width, height: plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(bounds.width, subviews)
        for (i, subview) in subviews.enumerated() {
            guard let frame = plan.frames[i] else {
                // A part that stepped aside is put out of sight (the line clips what lies outside it).
                subview.place(at: CGPoint(x: bounds.maxX + 2000, y: bounds.minY), proposal: .unspecified)
                continue
            }
            // (The chip has two forms: the one that was measured is the one that stands there.)
            let slack: CGFloat = subview[PartKey.self] == .chip ? 0.5 : 0
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width + slack, height: frame.height))
        }
    }

    private struct Plan {
        var width: CGFloat
        var height: CGFloat
        var frames: [CGRect?]
    }

    private func plan(_ proposed: CGFloat?, _ subviews: Subviews) -> Plan {
        let parts = subviews.map { $0[PartKey.self] }
        let index = { (part: Part) in parts.firstIndex(of: part) }
        let ideal = { (part: Part) -> CGFloat in index(part).map { subviews[$0].sizeThatFits(.unspecified).width } ?? 0 }
        let t = ideal(.title), n = ideal(.notes), g = ideal(.goal), long = ideal(.chip), p = ideal(.planned)
        let first = t + (long > 0 && !chipBelow ? spacing + long : 0) + (n > 0 ? spacing + n : 0)
        let second = p + (goalBelow && g > 0 ? (p > 0 ? Self.beside : 0) + g : 0)
        let width = proposed.flatMap { $0.isFinite ? $0 : nil } ?? max(first + (!goalBelow && g > 0 ? spacing + g : 0), second)
        // The chip has what the title leaves, and says itself shorter where that isn't enough.
        let end = goalBelow || g == 0 ? 0 : min(g, Self.goalMost) + spacing
        let left = chipBelow ? ProposedViewSize.unspecified : ProposedViewSize(width: max(0, width - end - t - spacing), height: nil)
        let c = index(.chip).map { subviews[$0].sizeThatFits(left).width } ?? 0
        let w = Self.widths(in: width, title: t, notes: n, goal: g, goalBelow: goalBelow, whole: whole, spacing: spacing, chip: chipBelow ? 0 : c)

        var frames = [CGRect?](repeating: nil, count: subviews.count)
        var height: CGFloat = 0
        var baseline: CGFloat = 0
        var titleWidth: CGFloat = 0
        var lead: CGFloat = 0
        if let i = index(.title) {
            let proposal = ProposedViewSize(width: w.title, height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            lead = max(0, (line - subviews[i].sizeThatFits(.unspecified).height) / 2)
            baseline = lead + subviews[i].dimensions(in: proposal)[.firstTextBaseline]
            titleWidth = min(size.width, w.title)
            frames[i] = CGRect(x: 0, y: lead, width: titleWidth, height: size.height)
            height = lead + size.height
        }
        // The chip right after the title, on its baseline. It is a little taller than the line and reaches into the
        // card's own room above and below, so a card with a chip is as tall as the others.
        var chipEnd: CGFloat = titleWidth
        if let i = index(.chip), c > 0 {
            let size = subviews[i].sizeThatFits(left)
            if chipBelow {
                frames[i] = CGRect(origin: CGPoint(x: 0, y: height + 4), size: size)
                height += 4 + size.height
            } else {
                let y = baseline - subviews[i].dimensions(in: left)[.firstTextBaseline]
                frames[i] = CGRect(origin: CGPoint(x: titleWidth + spacing, y: y), size: size)
                chipEnd = titleWidth + spacing + size.width
            }
        }
        // The day it was planned for, right under the title.
        var planned: CGRect?
        if let i = index(.planned), p > 0 {
            let size = subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let place = CGRect(x: 0, y: height + lead + PlannedDay.lead, width: min(size.width, width), height: size.height)
            planned = place
            frames[i] = place
            height = place.maxY
        }
        if let i = index(.goal), w.goal > 0 {
            // Under the title, or beside the day where that stands there already; else at the end of the line (in the
            // middle of the two lines, where there are two).
            let x = goalBelow ? planned.map { $0.maxX + Self.beside } ?? 0 : 0
            let proposal = ProposedViewSize(width: min(w.goal, max(0, width - x)), height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            let wide = min(size.width, w.goal, max(0, width - x))
            let words = subviews[i].dimensions(in: proposal)[.firstTextBaseline]
            let origin: CGPoint
            if !goalBelow {
                origin = CGPoint(x: width - wide, y: planned.map { ($0.maxY - size.height) / 2 } ?? baseline - words)
            } else if let day = index(.planned), let planned {
                origin = CGPoint(x: x, y: planned.minY + subviews[day].dimensions(in: .unspecified)[.firstTextBaseline] - words)
            } else {
                origin = CGPoint(x: 0, y: height + 2)
            }
            frames[i] = CGRect(origin: origin, size: CGSize(width: wide, height: size.height))
            height = max(height, origin.y + size.height)
        }
        if let i = index(.notes), w.notes > 0 {
            let proposal = ProposedViewSize(width: w.notes, height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            let origin = whole
                ? CGPoint(x: 0, y: height + 4)
                : CGPoint(x: chipEnd + spacing, y: baseline - subviews[i].dimensions(in: proposal)[.firstTextBaseline])
            frames[i] = CGRect(origin: origin, size: CGSize(width: min(size.width, w.notes), height: size.height))
            height = max(height, origin.y + size.height)
        }
        return Plan(width: width, height: max(height, line), frames: frames)
    }
}
