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

// MARK: - The size tag

/// A task's size as a small tag, XS to XXL (the web's `.hx-sz`): one width for all, so the tags stand in one column. A
/// finished task's is paler. A task without a size has the quietest tag there is, empty with a dashed edge: it keeps the
/// column and says nothing is set yet.
struct SizeTag: View {
    let size: TaskSize?
    var done = false

    /// Grows a little with the text size, every tag alike, so the column holds.
    @ScaledMetric(relativeTo: .caption2) private var scale: CGFloat = 1

    var body: some View {
        let k = min(scale, 1.4)
        let shape = RoundedRectangle(cornerRadius: 5 * k, style: .continuous)
        let edge: Color = done ? .line : .line2
        Text(verbatim: size?.tag ?? "")
            .font(.system(size: 10.5 * k, weight: .semibold))
            .tracking(0.21 * k)
            .monospacedDigit()
            .foregroundStyle(done ? .ink4 : .ink2)
            .lineLimit(1)
            .fixedSize()
            .frame(width: 32 * k, height: 18 * k)
            .overlay {
                if size == nil {
                    shape.strokeBorder(edge, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                } else {
                    shape.strokeBorder(edge, lineWidth: 1)
                }
            }
            .accessibilityHidden(true)
    }

    /// What VoiceOver says for a task's size: "Size: Some effort, about an hour".
    static func spoken(_ size: TaskSize?) -> String {
        size.map { "Size: \($0.word), \($0.time)" } ?? "Size: not set"
    }
}

/// The tag at a task's right end, as a button: a tap opens the six sizes ("How big is it?"), the current one checked;
/// picking one changes it (Undo, ⌘Z or a shake, takes it back). The tag answers in a 44-point square. With a pointer
/// (iPad) it says its word and time, as the web's tag does when pointed at.
struct SizeButton: View {
    let task: TaskItem
    /// Height of the column it stands in (the row's first line).
    var height: CGFloat = 44
    let pick: (TaskSize) -> Void

    var body: some View {
        Menu {
            SizeOptions(current: task.size, pick: pick)
        } label: {
            SizeTag(size: task.size, done: task.done)
                .frame(width: 44, height: height)
                .contentShape(Rectangle())
        }
        // XS to XXL top to bottom, as a size chart reads, wherever the menu opens.
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(task.size.map { "\($0.word) · \($0.time)" } ?? "How big is it?")
        .accessibilityLabel(SizeTag.spoken(task.size))
        .accessibilityHint("Changes how big it is")
        .accessibilityIdentifier("task.size")
    }
}

/// The six sizes, under "How big is it?": each its tag and word, its time under it, the current one checked.
struct SizeOptions: View {
    let current: TaskSize?
    let pick: (TaskSize) -> Void
    /// A sentence under the sizes (Claude's guess for a task being written).
    var footer: String?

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
            SizeOptions(current: task.size, pick: pick)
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

/// A task's words on its line: the title, its notes quietly beside it, and the name of the goal it leads to at the end,
/// in gray. When room runs short the notes go first, then the goal's name shortens (to a few letters; past that it
/// steps aside), and only then the title. Picked (`whole`), the title wraps and the notes follow under it; a goal's name
/// that doesn't fit beside the title goes under it, whole.
struct TaskLine: View {
    let title: String
    var notes = ""
    var goal: String?
    var done = false
    var whole = false
    /// The title's size: the lists' 16 points, or a day window's 15.
    var titleStep = Tokens.Typography.callout
    /// A tap on the goal's name (iPad, where it leads to the goal).
    var openGoal: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TaskLineLayout(whole: whole) {
            Text(title)
                .font(.token(titleStep))
                .foregroundStyle(done ? .ink3 : .ink)
                .lineLimit(whole ? nil : typeSize.isAccessibilitySize ? 3 : 1)
                .fixedSize(horizontal: false, vertical: whole)
                .layoutValue(key: TaskLineLayout.PartKey.self, value: .title)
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
                .contentShape(Rectangle().inset(by: -10))
                .onTapGesture(perform: openGoal)
                .hoverEffect(.highlight)
        } else {
            word
        }
    }
}

/// How `TaskLine` shares its width (see there).
struct TaskLineLayout: Layout {
    enum Part { case title, notes, goal }

    struct PartKey: LayoutValueKey {
        static let defaultValue = Part.title
    }

    /// The widths each part gets; 0: it steps aside. `goalBelow`: the goal's name has a line of its own, under the title.
    struct Widths: Equatable {
        var title: CGFloat
        var notes: CGFloat
        var goal: CGFloat
        var goalBelow = false
    }

    var whole = false
    var spacing: CGFloat = 10

    /// Notes narrower than this aren't worth showing.
    static let notesLeast: CGFloat = 48
    /// The goal's name is cut to this before the title gives way…
    static let goalLeast: CGFloat = 56
    /// …and steps aside where the title would be left less than this.
    static let titleLeast: CGFloat = 96

    /// One line: what each part gets of `width`, given what each would take (0: there is no such part).
    static func widths(in width: CGFloat, title t: CGFloat, notes n: CGFloat, goal g: CGFloat, spacing: CGFloat = 10) -> Widths {
        let goalPart = { (w: CGFloat) in w > 0 ? w + spacing : 0 }
        // Everything fits.
        if t + (n > 0 ? spacing + n : 0) + goalPart(g) <= width { return Widths(title: t, notes: n, goal: g) }
        // The notes take what's left beside the title, and go once that's too little to read.
        if n > 0 {
            let room = width - t - spacing - goalPart(g)
            if room >= notesLeast { return Widths(title: t, notes: room, goal: g) }
        }
        guard g > 0 else { return Widths(title: min(t, width), notes: 0, goal: 0) }
        // Then the goal's name shortens, to a few letters…
        let cut = max(min(g, goalLeast), width - t - spacing)
        let rest = width - cut - spacing
        if rest >= min(t, titleLeast) { return Widths(title: min(t, rest), notes: 0, goal: min(cut, g)) }
        // …and steps aside where even that would leave the title too little.
        return Widths(title: min(t, width), notes: 0, goal: 0)
    }

    /// Picked: the title whole (wrapping) and the notes under it; the goal's name beside the title where both fit on the
    /// line, or else on a line of its own under the title.
    static func wholeWidths(in width: CGFloat, title t: CGFloat, goal g: CGFloat, spacing: CGFloat = 10) -> Widths {
        guard g > 0 else { return Widths(title: width, notes: width, goal: 0) }
        if t + spacing + g <= width { return Widths(title: width - g - spacing, notes: width, goal: g) }
        return Widths(title: width, notes: width, goal: min(g, width), goalBelow: true)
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
        let t = ideal(.title), n = ideal(.notes), g = ideal(.goal)
        let width = proposed.flatMap { $0.isFinite ? $0 : nil } ?? (t + (n > 0 ? spacing + n : 0) + (g > 0 ? spacing + g : 0))
        let w = whole ? Self.wholeWidths(in: width, title: t, goal: g, spacing: spacing)
                      : Self.widths(in: width, title: t, notes: n, goal: g, spacing: spacing)

        var frames = [CGRect?](repeating: nil, count: subviews.count)
        var height: CGFloat = 0
        var baseline: CGFloat = 0
        if let i = index(.title) {
            let size = subviews[i].sizeThatFits(ProposedViewSize(width: w.title, height: nil))
            baseline = subviews[i].dimensions(in: ProposedViewSize(width: w.title, height: nil))[.firstTextBaseline]
            frames[i] = CGRect(origin: .zero, size: CGSize(width: min(size.width, w.title), height: size.height))
            height = size.height
        }
        let titleWidth = frames[index(.title) ?? 0]?.width ?? 0
        if let i = index(.goal), w.goal > 0 {
            let proposal = ProposedViewSize(width: w.goal, height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            let wide = min(size.width, w.goal)
            let origin = w.goalBelow
                ? CGPoint(x: 0, y: height + 2)
                : CGPoint(x: width - wide, y: baseline - subviews[i].dimensions(in: proposal)[.firstTextBaseline])
            frames[i] = CGRect(origin: origin, size: CGSize(width: wide, height: size.height))
            height = max(height, origin.y + size.height)
        }
        if let i = index(.notes), w.notes > 0 {
            let proposal = ProposedViewSize(width: w.notes, height: nil)
            let size = subviews[i].sizeThatFits(proposal)
            let origin: CGPoint
            if whole {
                origin = CGPoint(x: 0, y: height + 4)
            } else {
                origin = CGPoint(x: titleWidth + spacing, y: baseline - subviews[i].dimensions(in: proposal)[.firstTextBaseline])
            }
            frames[i] = CGRect(origin: origin, size: CGSize(width: min(size.width, w.notes), height: size.height))
            height = max(height, origin.y + size.height)
        }
        return Plan(width: width, height: height, frames: frames)
    }
}
