import SwiftUI

// The lines of the panel (Rows.tsx): a step with its ring, its words and its day; something in the way; a part's name.

/// The sizes the panel's lines share: every line is a card, as Tasks' are, and what is done lies on the gray shelf.
enum PanelLine {
    /// The two lines everything in the panel stands on. From its sides to its cards, and to every capsule and button; and to its words,
    /// its title among them: a card's ring stands right under them.
    static let side: CGFloat = TaskCard.margin
    static let words: CGFloat = TaskCard.mark
    /// As high as a finger needs.
    static let height: CGFloat = TaskCard.line
    /// Over and under a line's words: one line of them stands in the middle of that height; of more, the first does, by its
    /// sign.
    static let air: CGFloat = 14
    /// The room of a line's sign, before its words.
    static let sign: CGFloat = 12 + TaskCard.column
}

extension EnvironmentValues {
    /// What the panel's lines stand on, and the signs in them are filled with; on the map, the page.
    @Entry var panelSurface = Color.surface
}

/// A step: its ring ticks it, its day changes it, and a tap on its words opens what else there is to do with it, right here.
/// A long press has its task's own menu.
struct RoadmapStepRow: View {
    let step: RoadmapWorld.Step
    let now: Int
    /// Its place on the shelf of what is done.
    var shelf: ShelfPlace?
    @Binding var open: String?
    let map: RoadmapMap
    let act: RoadmapActions
    @TextScale(relativeTo: .callout) private var text: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelSurface) private var surface

    private var isOpen: Bool { open == step.key }
    private var title: String {
        guard let goal = act.goals.goal(step.task?.goalId), goal.id == map.openGoal else { return RoadmapWords.untitled(step.title) }
        return RoadmapWords.called(step, on: goal)
    }
    private var ticked: Bool { map.ticked.contains(step.key) }

    var body: some View {
        if let task = step.task { card(task) }
    }

    /// Its task's own card, as it is on Tasks: the box, the words on one line until it is opened, and the day at its end; left
    /// behind, the day it was for stands under them, and at the end is the way to today.
    private func card(_ task: TaskItem) -> some View {
        let line = (shelf == nil ? TaskCard.line : TaskCard.doneLine) * text
        let late = !step.done && step.n < now, spread = Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button { map.tick(task) } label: {
                    CheckCircle(checked: step.done != ticked, size: TaskCard.box, progress: Parts.progress(task), quiet: shelf != nil)
                        .frame(width: 44, height: line)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(step.done ? tr("Mark “{title}” as open", ["title": title]) : tr("Mark “{title}” as done", ["title": title]))
                .accessibilityValue(step.done ? tr("Done") : tr("Open"))
                .accessibilityIdentifier("roadmap.panel.ring")
                .padding(.leading, -(44 - TaskCard.box) / 2)
                .padding(.trailing, TaskCard.column - (44 + TaskCard.box) / 2)
                Button {
                    withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { open = isOpen ? nil : step.key }
                } label: {
                    TaskLine(title: title, done: step.done, whole: isOpen, planned: late ? RoadmapWords.lineDay(step.n, now: now) : nil)
                        .padding(.vertical, late ? 6 * text : (line - 22 * text) / 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RowTapStyle())
                .accessibilityLabel(title)
                .accessibilityValue(RoadmapWords.lineDay(step.n, now: now))
                .accessibilityHint(isOpen ? tr("Hides what else can be done with it") : tr("Shows what else can be done with it"))
                .accessibilityIdentifier("roadmap.panel.step")
                .accessibilityActions { act.menu(task).spoken }
                Group {
                    if late {
                        DayMoveButton(label: tr("Today|move")) { act.move([task], to: act.today) }
                            .padding(.trailing, 12 - QuietButtonStyle.inset)
                    } else {
                        day(task)
                    }
                }
                .frame(height: line)
            }
            if isOpen { more(task) }
        }
        .padding(.leading, 12)
        .frame(minHeight: line)
        .background { TaskCardFace(done: step.done, picked: isOpen, fill: surface, shelf: shelf) }
        .animation(spread, value: isOpen)
        .cardShape()
        .contextMenu { act.menu(task) }
        // (As the lines make room for each other, all of one goes together.)
        .geometryGroup()
        .padding(.vertical, shelf == nil ? TaskCard.gap / 2 : 0)
    }

    @ViewBuilder
    private func day(_ task: TaskItem) -> some View {
        let label = Text(RoadmapWords.lineDay(step.n, now: now))
            .type(Tokens.Typography.footnote)
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .fixedSize()
            .padding(.leading, 12)
            .padding(.trailing, 12)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        if step.done {
            label.accessibilityHidden(true)
        } else {
            RoadmapDayButton(day: task.date, today: act.today, phone: act.phone) { act.move([task], to: $0) } label: { label }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(tr("Change the day: {day}", ["day": RoadmapWords.fullDay(step.n, now: now)]))
        }
    }

    /// What else there is to do with it.
    private func more(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let size = task.size {
                Text(size.time.prefix(1).uppercased() + size.time.dropFirst())
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
            }
            RoadmapWrap(spacing: 8) {
                if !step.done {
                    if step.n != now { Button(tr("Today")) { act.move([task], to: DayKey(ordinal: now)) } }
                    if step.n != now + 1 { Button(tr("Tomorrow")) { act.move([task], to: DayKey(ordinal: now + 1)) } }
                }
                Button(tr("Open in Tasks")) { act.open(task) }
            }
            .buttonStyle(SecondaryButtonStyle(compact: true))
        }
        .padding(.leading, TaskCard.column)
        .padding(.trailing, 10)
        .padding(.top, -6)
        .padding(.bottom, 7)
        .transition(.opacity)
    }
}

/// Something in the way: what and when; opened, why it is there and the one thing to do about it, on the quiet ground an
/// open step has. Once a step is planned for it, only the outline of its stone is left, and it says which step.
struct RoadmapSnagRow: View {
    let hurdle: RoadmapHurdle
    let goal: Goal
    let now: Int
    let open: Bool
    let onOpen: () -> Void
    let act: RoadmapActions
    @TextScale(relativeTo: .callout) private var text: CGFloat
    @Environment(\.panelSurface) private var surface

    var body: some View {
        let words = RoadmapWords.snagWords(hurdle, now: now), met = hurdle.fix != nil
        let when = hurdle.n > now ? RoadmapWords.shortDay(hurdle.n, now: now) : tr("Now")
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 0) {
                    RoadmapStone(r: 7 * min(text, 1.4), met: met)
                        .frame(width: PanelLine.sign, height: PanelLine.height * text)
                    Text(words.title)
                        .type(Tokens.Typography.callout)
                        .foregroundStyle(met ? .ink3 : .ink)
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, PanelLine.air * text)
                        .frame(maxWidth: .infinity, minHeight: PanelLine.height * text, alignment: .leading)
                    Text(when)
                        .type(Tokens.Typography.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(minHeight: PanelLine.height * text)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(words.title)
            .accessibilityValue([when, met ? tr("A step is planned for it") : ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint(open ? tr("Hides why") : tr("Shows why"))
            .accessibilityIdentifier("roadmap.panel.snag")
            if open { why(words.why) }
        }
        .environment(\.panelSurface, open ? .surface3 : surface)
        .background { TaskCardFace(done: false, picked: open, fill: surface) }
        .padding(.vertical, TaskCard.gap / 2)
        .geometryGroup()
    }

    private func why(_ why: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !why.isEmpty { Text(why) }
            if let fix = hurdle.fix {
                Text(tr("{step} is planned for it"), placing: ["step": strong(fix.title)])
            } else {
                switch hurdle.remedy {
                case .add(let title, _)?: Text(tr("AI suggests: {step}"), placing: ["step": strong(title)])
                case .move(let task, let n)? where n > now:
                    Text(tr("{step} would fit better on {day}", ["day": RoadmapWords.midDay(n, now: now)]), placing: ["step": strong(task.title)])
                default: EmptyView()
                }
                RoadmapWrap(spacing: 8) {
                    if hurdle.remedy != nil {
                        Button(RoadmapWords.remedyWords(hurdle, now: now)) { act.answer(hurdle, goal) }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                            .accessibilityIdentifier("roadmap.panel.remedy")
                    }
                    Button(tr("Not an obstacle")) { act.wave(hurdle) }
                        .buttonStyle(RoadmapPlainStyle())
                        .accessibilityIdentifier("roadmap.panel.notAnObstacle")
                }
                // (Alone, its words stand under the others.)
                .padding(.leading, hurdle.remedy == nil ? -RoadmapPlainStyle.side : 0)
                .padding(.top, 4)
            }
        }
        .type(Tokens.Typography.footnote)
        .foregroundStyle(.ink3)
        .padding(.leading, PanelLine.sign)
        .padding(.trailing, 14)
        .padding(.top, -4)
        .padding(.bottom, 12)
        .transition(.opacity)
    }

    private func strong(_ words: String) -> Text { Text(words).fontWeight(.medium).foregroundStyle(.ink) }
}

/// A step Claude suggests: nothing to tick yet.
struct RoadmapIdeaRow: View {
    let step: RoadmapWorld.Step
    let now: Int
    @TextScale(relativeTo: .callout) private var text: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            DashedBox(size: TaskCard.box)
                .frame(width: PanelLine.sign, height: PanelLine.height * text)
            Text(step.title)
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink2)
                .padding(.vertical, PanelLine.air * text)
                .frame(maxWidth: .infinity, minHeight: PanelLine.height * text, alignment: .leading)
            Text(RoadmapWords.lineDay(step.n, now: now))
                .type(Tokens.Typography.footnote)
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: PanelLine.height * text)
        }
        .background { Card.shape.strokeBorder(.ink4, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])) }
        .padding(.vertical, TaskCard.gap / 2)
        .accessibilityElement(children: .combine)
    }
}

/// A part of the list: its name, and what stands across from it.
struct RoadmapPart<More: View>: View {
    let name: String
    @ViewBuilder let more: More

    var body: some View {
        HStack(spacing: 8) {
            PartName(name: name)
            Spacer(minLength: 0)
            // (What answers a finger there reaches past the line.)
            more.padding(.vertical, -14).padding(.trailing, -QuietButtonStyle.inset)
        }
        .padding(.horizontal, PanelLine.words - PanelLine.side)
        .padding(.top, 20)
        .padding(.bottom, 6)
    }
}

extension RoadmapPart where More == EmptyView {
    init(name: String) { self.init(name: name) { EmptyView() } }
}

// MARK: - Pieces

/// A button that opens the month to pick a day in: a glass sheet on iPhone, beside the button on iPad. The day picked shows
/// for a moment; what it changes is changed as the month goes.
struct RoadmapDayButton<Label: View>: View {
    let day: DayKey?
    let today: DayKey
    let phone: Bool
    var onOpen: () -> Void = {}
    let onPick: (DayKey) -> Void
    @ViewBuilder let label: Label
    @State private var picking = false

    var body: some View {
        Button {
            onOpen()
            picking = true
        } label: {
            label
        }
        .modifier(RoadmapDayPicker(isPresented: $picking, day: day, today: today, phone: phone, onPick: onPick))
    }
}

/// The month to pick a day from: a popover on iPad, a sheet as tall as the month on iPhone.
struct RoadmapDayPicker: ViewModifier {
    @Binding var isPresented: Bool
    let day: DayKey?
    let today: DayKey
    let phone: Bool
    let onPick: (DayKey) -> Void
    @State private var picked: DayKey?

    func body(content: Content) -> some View {
        content
            .popover(isPresented: $isPresented) {
                RoadmapMonth(day: picked ?? day, today: today, phone: phone) { day in
                    picked = day
                    Task {
                        try? await Task.sleep(for: .milliseconds(180))
                        isPresented = false
                    }
                }
            }
            .onChange(of: isPresented) { _, open in
                if open { return Haptics.open() }
                guard let day = picked else { return }
                picked = nil
                onPick(day)
            }
    }
}

private struct RoadmapMonth: View {
    let day: DayKey?
    let today: DayKey
    let phone: Bool
    let onPick: (DayKey) -> Void
    @State private var height: CGFloat = 400

    var body: some View {
        // (A day gone by is no day to plan for: the month is this one then.)
        let ahead = day.flatMap { $0 >= today ? $0 : nil }
        CalendarMonth(picked: ahead, today: today, around: ahead ?? today, large: phone, earliest: today, onPick: onPick)
            .padding(phone ? 20 : 16)
            .frame(width: phone ? nil : 340)
            // Its own height, whatever the sheet offers, for the sheet to be that tall.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: phone ? .infinity : nil, alignment: .top)
            .fittedSheet(height: height)
            .presentationCompactAdaptation(.sheet)
    }
}

/// A quiet way out, beside a button: words alone, as high as the button.
struct RoadmapPlainStyle: ButtonStyle {
    static let side: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink3)
            .padding(.horizontal, Self.side)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

/// Things side by side, on the next line where there is no more room (the web's `flex-wrap`).
struct RoadmapWrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.map(\.height).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[i].place(at: CGPoint(x: x, y: y + row.height / 2), anchor: .leading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var out: [Row] = []
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil))
            if let last = out.last, last.width + spacing + size.width <= width + 0.5 {
                out[out.count - 1].items.append(i)
                out[out.count - 1].width += spacing + size.width
                out[out.count - 1].height = max(last.height, size.height)
            } else {
                out.append(Row(items: [i], width: size.width, height: size.height))
            }
        }
        return out
    }
}
