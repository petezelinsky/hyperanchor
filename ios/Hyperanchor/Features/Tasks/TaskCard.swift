import SwiftUI
import UIKit

// A task as a card, black and white, wherever tasks are listed (the web's `CARD` and `face`): its box, its words, the
// goal it leads to as a gray word, and its size as a small tag at its right end, which is also the way to change it.

/// The measures of a task's card.
enum TaskCard {
    static let radius: CGFloat = 10
    /// Between two cards.
    static let gap: CGFloat = 6
    /// From the screen's edges on iPhone (on iPad the cards fill the page's column).
    static let margin: CGFloat = 12
}

/// How a task's card looks: an open task is a white card with a pale edge; a finished one has sunk into the page
/// (filled, no edge); a picked one is a shade darker with a firm edge.
struct TaskCardFace: View {
    let done: Bool
    let picked: Bool
    var radius: CGFloat = TaskCard.radius
    /// An open card's own color: the page's, or a window's where it lies in one.
    var fill: Color = .surface

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if picked {
                shape.fill(.surface3).strokeBorder(.ink4, lineWidth: 1)
            } else if done {
                shape.fill(.canvas)
            } else {
                shape.fill(fill).strokeBorder(.line, lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// A card as a row of a list: 6 points between cards, 12 from the screen's edges on iPhone (none in iPad's column),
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

// MARK: - Coming into the list

/// A task just spoken comes into its list once the voice screen is gone: out of a soft blur, settling up 12 points,
/// each a moment after the one before (with Reduce Motion it only fades in). Until then its row holds its place,
/// unseen.
struct Arriving: ViewModifier {
    let id: String

    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Each row this much after the one before it.
    static let stagger = 0.07

    func body(content: Content) -> some View {
        let order = store.arriving[id]
        let hidden = order != nil && !store.landing
        content
            .opacity(hidden ? 0 : 1)
            .blur(radius: hidden && !reduceMotion ? 6 : 0)
            .offset(y: hidden && !reduceMotion ? 12 : 0)
            .animation(order.map { (reduceMotion ? Motion.out(Tokens.Motion.fast) : Motion.out(0.6)).delay(Self.stagger * Double($0)) },
                       value: store.landing)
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
        let quiet = done || size == nil
        Text(verbatim: size?.tag ?? "–")
            .font(.system(size: 10.5 * k, weight: .semibold))
            .tracking(0.21 * k)
            .monospacedDigit()
            .foregroundStyle(quiet ? .ink4 : .ink2)
            .lineLimit(1)
            .fixedSize()
            .frame(width: 32 * k, height: 18 * k)
            .overlay {
                RoundedRectangle(cornerRadius: 5 * k, style: .continuous).strokeBorder(quiet ? .line : .line2, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    /// What VoiceOver says for a task's size, in the web's words: "Size M: Some effort" (", Claude's guess" when
    /// Claude guessed it), or "Size: none".
    static func spoken(_ size: TaskSize?, guessed: Bool = false) -> String {
        guard let size else { return "Size: none" }
        return "Size \(size.tag): \(size.word)" + (guessed ? ", Claude's guess" : "")
    }

    /// What a size means, as the web's tag says it when pointed at: "Some effort · about an hour".
    static func tip(_ size: TaskSize) -> String { "\(size.word) · \(size.time)" }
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
        .help(task.size.map(SizeTag.tip) ?? "How big is it?")
        .accessibilityLabel(SizeTag.spoken(task.size, guessed: SizeOptions.guessed(task)))
        .accessibilityHint(task.size == nil ? "Set it" : "Change")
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

    /// The task's size is Claude's guess.
    static func guessed(_ task: TaskItem) -> Bool { task.size != nil && task.sizeBy == .ai }

    /// Under a task's sizes, where Claude guessed it.
    static func footer(_ task: TaskItem) -> String? { guessed(task) ? "Claude's guess. Your pick replaces it." : nil }

    var body: some View {
        Section("How big is it?") {
            ForEach(TaskSize.allCases) { size in
                Toggle(isOn: Binding(get: { current == size }, set: { _ in pick(size) })) {
                    Text(verbatim: "\(size.tag)  \(size.word)")
                    Text(size.time)
                }
            }
        }
        if let footer {
            Section {
                Text(footer)
            }
        }
    }
}

/// "Size" in a task's menu: the sizes one level in, the current one named beside it.
struct SizeMenu: View {
    let task: TaskItem
    let pick: (TaskSize) -> Void

    var body: some View {
        Menu {
            SizeOptions(current: task.size, pick: pick, footer: SizeOptions.footer(task))
        } label: {
            Label("Size", systemImage: "tag")
            if let size = task.size { Text(verbatim: "\(size.tag) · \(size.word)") }
        }
    }
}

// MARK: - The goal

/// "A step towards" in a task's menu (the web's): the open goals, and the task's own whatever became of it, its own
/// checked. Choosing one ties the task to it; choosing the checked one lets it go. Then the way to the goal itself.
struct GoalChoices: View {
    let task: TaskItem
    let goals: [Goal]
    let link: (String?) -> Void
    let open: (String) -> Void

    var body: some View {
        let offered = goals.filter { !$0.reached || $0.id == task.goalId }
        if !offered.isEmpty {
            Section("A step towards") {
                ForEach(offered) { goal in
                    Toggle(isOn: Binding(get: { task.goalId == goal.id }, set: { _ in link(task.goalId == goal.id ? nil : goal.id) })) {
                        Text(Self.short(goal.title))
                    }
                }
                if let id = task.goalId, goals.contains(where: { $0.id == id }) {
                    Button("Open goal", systemImage: "arrow.up.right") { open(id) }
                }
            }
        }
    }

    /// Long names cut to 32 characters, as on the web.
    static func short(_ title: String) -> String {
        title.count > 32 ? String(title.prefix(31)) + "…" : title
    }
}

// MARK: - The words

/// A task's words: its title, its notes quietly beside it, and the name of the goal it leads to, in gray (the web's
/// row). On iPhone the goal's name has a line of its own under the title, which keeps the room it needs; on iPad it
/// stands at the line's end beside the size, at most 190 points, and the title gives way first. Notes give way before
/// either. Picked (`whole`), the title wraps and the notes follow under it.
struct TaskLine: View {
    let title: String
    var notes = ""
    var goal: String?
    var done = false
    var whole = false
    /// The goal's name under the title (iPhone) rather than at the line's end (iPad).
    var goalBelow = false
    /// The title's size: the lists' 16 points, or a day window's 15.
    var titleStep = Tokens.Typography.callout
    /// A tap on the goal's name: it leads to the goal.
    var openGoal: (() -> Void)?
    /// A big task's offer or count, right after its title (the notes follow it).
    var chip: PartsChip?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TaskLineLayout(whole: whole, goalBelow: goalBelow) {
            Text(title)
                .font(.token(titleStep))
                .foregroundStyle(done ? .ink3 : .ink)
                .lineLimit(whole ? nil : typeSize.isAccessibilitySize ? 3 : 1)
                .fixedSize(horizontal: false, vertical: whole)
                .layoutValue(key: TaskLineLayout.PartKey.self, value: .title)
            if let chip {
                chip.layoutValue(key: TaskLineLayout.PartKey.self, value: .chip)
            }
            if !notes.isEmpty {
                Text(whole ? notes : notes.replacing(/\s*\n\s*/, with: " · "))
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(whole ? .ink2 : .ink3)
                    .lineLimit(whole ? nil : 1)
                    .fixedSize(horizontal: false, vertical: whole)
                    .layoutValue(key: TaskLineLayout.PartKey.self, value: .notes)
            }
            if let goal {
                goalWord(goal)
                    .layoutValue(key: TaskLineLayout.PartKey.self, value: .goal)
            }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private func goalWord(_ goal: String) -> some View {
        let word = Text(goal)
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .lineLimit(1)
        if let openGoal {
            word
                .contentShape(GoalReach())
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 5, style: .continuous).inset(by: -4))
                .onTapGesture(perform: openGoal)
                .hoverEffect(.highlight)
                .help("Goal: \(goal)")
        } else {
            word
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
    enum Part { case title, notes, goal, chip }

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
    var spacing: CGFloat = 10

    /// Notes narrower than this aren't worth showing.
    static let notesLeast: CGFloat = 48
    /// The goal's name at the line's end takes at most this (the web's 190 px).
    static let goalMost: CGFloat = 190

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
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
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
        let t = ideal(.title), n = ideal(.notes), g = ideal(.goal), c = ideal(.chip)
        let first = t + (c > 0 ? spacing + c : 0) + (n > 0 ? spacing + n : 0)
        let width = proposed.flatMap { $0.isFinite ? $0 : nil } ?? (goalBelow ? max(first, g) : first + (g > 0 ? spacing + g : 0))
        let w = Self.widths(in: width, title: t, notes: n, goal: g, goalBelow: goalBelow, whole: whole, spacing: spacing, chip: c)

        var frames = [CGRect?](repeating: nil, count: subviews.count)
        var height: CGFloat = 0
        var baseline: CGFloat = 0
        var titleWidth: CGFloat = 0
        if let i = index(.title) {
            let proposal = ProposedViewSize(width: w.title, height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            baseline = subviews[i].dimensions(in: proposal)[.firstTextBaseline]
            titleWidth = min(size.width, w.title)
            frames[i] = CGRect(origin: .zero, size: CGSize(width: titleWidth, height: size.height))
            height = size.height
        }
        // The chip right after the title, centred on its first line.
        var chipEnd: CGFloat = titleWidth
        if let i = index(.chip), c > 0 {
            let size = subviews[i].sizeThatFits(.unspecified)
            let firstLine = baseline + 5
            let y = max(0, firstLine / 2 - size.height / 2)
            frames[i] = CGRect(origin: CGPoint(x: titleWidth + spacing, y: y), size: size)
            chipEnd = titleWidth + spacing + size.width
            height = max(height, y + size.height)
        }
        if let i = index(.goal), w.goal > 0 {
            let proposal = ProposedViewSize(width: w.goal, height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            let wide = min(size.width, w.goal)
            let origin = goalBelow
                ? CGPoint(x: 0, y: height + 2)
                : CGPoint(x: width - wide, y: baseline - subviews[i].dimensions(in: proposal)[.firstTextBaseline])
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
        return Plan(width: width, height: height, frames: frames)
    }
}
