import SwiftUI

/// A step of one's own, always at the panel's foot: its words, and its day once there are any (today unless another is
/// picked). Return or the arrow adds it, and the line waits for the next one. What is written stays with the goal until it is
/// added, or put away with Esc. It looks and works as the line new tasks are written in on iPhone (`ComposerBar`), and rides
/// on the keyboard as that one does: with the sheet kept low under a route it leaves it for that, and stands over the page.
struct RoadmapWriter: View {
    let goal: String
    let now: Int
    let map: RoadmapMap
    let act: RoadmapActions
    let surface: Color
    /// How far it stands over the panel's foot, less than 0 for into the home indicator's room; over the keyboard, right over it.
    let foot: CGFloat
    /// The one over the page, on the keyboard (`RoadmapMap.riding`).
    let riding: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Toaster.self) private var toaster
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 50
    @State private var draft: RoadmapMap.Draft
    @FocusState private var focused: Bool

    init(goal: String, now: Int, map: RoadmapMap, act: RoadmapActions, surface: Color, foot: CGFloat, riding: Bool = false) {
        self.goal = goal
        self.now = now
        self.map = map
        self.act = act
        self.surface = surface
        self.foot = foot
        self.riding = riding
        _draft = State(initialValue: map.drafts[goal] ?? .init(day: now))
    }

    private var words: String { draft.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasWords: Bool { !words.isEmpty }
    /// (A day gone by meanwhile is no day to plan for.)
    private var day: Int { max(draft.day, now) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: height / 2, style: .continuous) }
    /// Under a route the sheet keeps low, with no room over this line: what the app has to say takes its place there.
    private var low: Bool { act.phone && map.routed && map.lift == .low && !riding }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                ComposerField(text: $draft.text, style: .callout, spoken: tr("Add a step"), hint: tr("Return adds the step and keeps the field for the next one"),
                              identifier: "roadmap.write", onReturn: submit, onEscape: letGo)
                    .focused($focused)
                    // In its place the moment the field is empty: it never fades or slides in.
                    .overlay(alignment: .topLeading) {
                        Text(tr("Add a step"))
                            .font(.token(Tokens.Typography.callout))
                            .foregroundStyle(.ink3)
                            .lineLimit(1)
                            .opacity(draft.text.isEmpty ? 1 : 0)
                            .transaction { $0.animation = nil }
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            }
            .padding(.leading, FieldRound.words)
            .padding(.vertical, 14)
            .frame(minHeight: height, alignment: .leading)
            if hasWords {
                HStack(spacing: 2) {
                    when
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(tr("Change the day: {day}", ["day": RoadmapWords.fullDay(day, now: now)]))
                        .accessibilityIdentifier("roadmap.write.day")
                    Button(action: submit) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.onPrimary)
                            .frame(width: height - 12, height: height - 12)
                            .background(.primaryFill, in: Circle())
                            .padding(6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel(tr("Add"))
                    .accessibilityIdentifier("roadmap.write.add")
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.7, anchor: .trailing)))
            } else {
                Color.clear.frame(width: 18, height: 1)
            }
        }
        .contentShape(shape)
        // The whole field takes the tap, not just the line of text.
        .onTapGesture { focused = true }
        .glassSurface(shape)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: hasWords)
        .opacity(low && toaster.current != nil ? 0 : 1)
        .animation(.easeOut(duration: Tokens.Motion.fast), value: low && toaster.current != nil)
        .padding(.horizontal, TaskCard.margin)
        .padding(.top, 8)
        .padding(.bottom, focused && act.phone ? 8 : foot)
        // What scrolls toward it fades into the panel before it reaches the field, and never shows behind or below it.
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [surface.opacity(0), surface], startPoint: .top, endPoint: .bottom).frame(height: 28)
                surface
            }
            .padding(.top, -20)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
        .geometryGroup()
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: focused)
        .toastInset(low ? 0 : height + 16)
        .onChange(of: draft) { _, now in map.drafts[goal] = now.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : now }
        // Another goal: what was being written for that one.
        .onChange(of: goal) { _, goal in
            focused = false
            draft = map.drafts[goal] ?? .init(day: now)
        }
        .task(id: map.writing) {
            guard map.writing, !riding else { return }
            // (A panel that has just come up is in its place first.)
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            focused = true
            map.writing = false
        }
        .modifier(Riding(on: riding, map: map, focused: $focused, draft: $draft, kept: { map.drafts[goal] ?? .init(day: now) }))
    }

    /// Its day, which opens the month. (Over the page the sheet has to show that.)
    @ViewBuilder
    private var when: some View {
        let label = Text(RoadmapWords.lineDay(day, now: now))
            .type(Tokens.Typography.footnote, weight: .medium)
            .monospacedDigit()
            .foregroundStyle(.ink)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: height)
            .contentShape(Rectangle())
        if riding {
            Button { map.picking = true } label: { label }
        } else {
            RoadmapDayButton(day: DayKey(ordinal: day), today: act.today, phone: act.phone) { picked in
                draft.day = picked.ordinal
                focused = true
            } label: {
                label
            }
        }
    }

    private func submit() {
        let title = words.cut(to: TaskItem.titleMax)
        guard !title.isEmpty else {
            draft.text = ""
            focused = false
            return
        }
        act.add(title, on: DayKey(ordinal: day), to: goal)
        draft.text = ""
        if !focused { focused = true }
    }

    /// Esc: what was typed is let go; the panel stays.
    private func letGo() {
        draft = .init(day: now)
        focused = false
    }
}

/// The line leaves a sheet kept low for the keyboard, and comes back to it. Over the page it is written in at once, tells the
/// map how much of the road it leaves in sight, and goes with the keyboard; the one in the sheet has the same words then.
private struct Riding: ViewModifier {
    let on: Bool
    let map: RoadmapMap
    @FocusState.Binding var focused: Bool
    @Binding var draft: RoadmapMap.Draft
    let kept: () -> RoadmapMap.Draft

    func body(content: Content) -> some View {
        if on {
            content
                .onGeometryChange(for: Double.self) { Double($0.frame(in: .global).minY) } action: { map.keyboard(at: $0) }
                .onAppear { focused = true }
                .onChange(of: focused) { _, on in if !on, !map.picking { map.ride(false) } }
                .onChange(of: map.riding) { _, on in focused = on }
                // (The month takes the keyboard's place without a word to SwiftUI: let go of here, it can be asked for again.)
                .onChange(of: map.picking) { _, on in focused = !on }
                .onChange(of: map.picked) { _, day in
                    guard let day else { return }
                    draft.day = day
                    map.picked = nil
                }
        } else {
            content.onChange(of: map.riding) { _, on in if !on { draft = kept() } }
        }
    }
}
