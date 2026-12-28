import SwiftUI

/// iPhone: what there is to do, at the bottom of the screen where the thumb is — the field new tasks are written in, and
/// Speak. The field works like the message field people already know: write, then Return or the arrow adds the
/// task and the field stays for the next one. Before anything is typed, the round button after it is Speak; with words
/// in the field it becomes the arrow that adds them. While writing, the bar rides on top of the keyboard. The
/// keyboard goes away the usual ways: drag the list down, tap anywhere outside, or Return on an empty
/// field. What's written and not yet added stays in the field from page to page (`Router.draft`). As the words rest,
/// Claude's guess of the task's size shows at the field's end as a small tag, a tap away from the six sizes; the task
/// gets the size shown (the person's pick wins). Over the field stand the person's goals (`GoalStrip`): a tap on one, and the
/// task is a step towards it. (Liquid Glass on
/// iOS 26 and later; a material before, and solid with Reduce Transparency. iPad keeps the web's "New task" row at the
/// top of the list and Focus in the bar on top.)
struct ComposerBar: View {
    var focus: FocusState<TaskField?>.Binding
    var placeholder = tr("New task")
    /// What VoiceOver calls the field: where the page shows several days, it says which one the task goes to.
    var spoken = tr("New task")
    /// The server offers speaking tasks: Speak shows while the field is empty.
    let speaks: Bool
    /// How often the field, and Speak, were named to someone new: each time it shows itself.
    struct Calls: Equatable { var field = 0, speak = 0 }
    var calls = Calls()
    /// Adds a task with these words (trimmed, never empty) and the size it takes: the person's pick, or Claude's guess
    /// for its very words (none: it's sized in the background).
    /// Said inside the bar's own animation: whatever the page changes there moves with the row coming in.
    let add: (String, SizeChange?) -> Void

    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @State private var guesser = SizeGuesser.shared
    /// Its words say that it is for many days ("Read every day"), and the person took that back.
    @State private var once = false
    /// The goal it is a step towards, and the one a task was written for last: that one comes first the next time.
    @State private var goal: String?
    @State private var latest: String?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The field and the round button are one height, growing with the text size.
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 50
    /// The field has the keyboard. Kept here, beside the field, and passed on to the page's own focus (`focus`), which
    /// the page also uses to ask for the keyboard (N, a "+", the welcome note).
    @FocusState private var fieldFocused: Bool

    /// Between the field and the round buttons.
    private let gap: CGFloat = FieldRound.gap

    private var writing: Bool { fieldFocused }
    private var words: String { router.draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasWords: Bool { !words.isEmpty }
    private var rhythm: Rhythm? { hasWords ? Rhythm.read(words) : nil }
    /// The day the task goes to.
    private var writesFor: DayKey { max(router.tab == .day ? router.selected : clock.today, clock.today) }

    var body: some View {
        let rhythm = rhythm, offered = offered, strip = strip(rhythm, offered)
        VStack(alignment: .leading, spacing: 0) {
            if strip {
                GoalStrip(goals: offered, picked: $goal) {
                    if let rhythm { RhythmChip(rhythm: rhythm, day: writesFor, on: !once) { once.toggle() }.transition(.opacity.combined(with: .scale(scale: 0.9))) }
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
            bar
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // What scrolls toward the bar fades into the page before it reaches the field, and never shows behind or below it.
        .background {
            ZStack {
                // The fade starts above the bar, over the end of the list: there the list keeps its taps.
                VStack(spacing: 0) {
                    LinearGradient(colors: [Color.surface.opacity(0), .surface], startPoint: .top, endPoint: .bottom)
                        .frame(height: 32)
                    Color.surface
                }
                .padding(.top, -24)
                .allowsHitTesting(false)
                // Within the bar nothing behind it answers: a tap beside a button never reaches a row it can't see.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: rhythm == nil)
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: strip)
        .onChange(of: rhythm == nil) { _, none in if none { once = false } }
        // (Nothing written after all: nothing is chosen for it either.)
        .onChange(of: writing) { _, on in if !on, !hasWords { goal = nil } }
        // Toasts float just above the bar, not over it.
        .toastInset(height + 16 + 8 + (strip ? GoalStripStart.height : 0))
    }

    /// The goals ahead, the nearest first, as they stand on the road; and before them the one a task was just written for.
    private var offered: [Goal] {
        let ahead = goals.active.sorted { a, b in
            (a.due?.ordinal ?? .max, a.createdAt, a.id) < (b.due?.ordinal ?? .max, b.createdAt, b.id)
        }
        return ahead.filter { $0.id == latest } + ahead.filter { $0.id != latest }
    }

    /// Over the field: while it is being written in, and as long as something is chosen for what stands in it.
    private func strip(_ rhythm: Rhythm?, _ offered: [Goal]) -> Bool {
        rhythm != nil || (!offered.isEmpty && (writing || (hasWords && goal != nil)))
    }

    private var bar: some View {
        // The round buttons stay level with the field's last line when a long title wraps.
        HStack(alignment: .bottom, spacing: 0) {
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: gap) {
                    HStack(alignment: .bottom, spacing: gap) {
                        field.glassEffect(.regular.interactive(), in: shape).modifier(Answers(call: calls.field, by: 1.03))
                        trailing.modifier(Answers(call: calls.speak, by: 1.12))
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: gap) {
                    field.background {
                        if reduceTransparency {
                            shape.fill(.surface).strokeBorder(.line2, lineWidth: 1)
                        } else {
                            shape.fill(.bar)
                        }
                    }
                    .modifier(Answers(call: calls.field, by: 1.03))
                    trailing.modifier(Answers(call: calls.speak, by: 1.12))
                }
            }
        }
        .overlay(alignment: .bottomTrailing) { adding }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: writing)
        // Riding on the keyboard the bar moves as one piece; what changes inside it is measured from the bar.
        .geometryGroup()
        .onChange(of: fieldFocused) { _, has in
            if has {
                if focus.wrappedValue != .newTitle { focus.wrappedValue = .newTitle }
            } else if focus.wrappedValue == .newTitle {
                focus.wrappedValue = nil
            }
        }
        .sizeGuesses()
        .onAppear { guesser.write(router.draft) }
    }

    // MARK: The field

    private var field: some View {
        HStack(spacing: 12) {
            // (The words alone, which stay where they are when the writing starts.)
            ComposerField(text: draft, style: .callout, spoken: spoken,
                          hint: tr("Return adds the task and keeps the field for the next one"), identifier: "composer.title",
                          onReturn: submit, onEscape: letGo)
                .focused(focus, equals: .newTitle)
                .focused($fieldFocused)
                // In its place the moment the field is empty: it never fades or slides in.
                .overlay(alignment: .topLeading) {
                    Text(placeholder)
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink3)
                        .lineLimit(1)
                        .opacity(router.draft.isEmpty ? 1 : 0)
                        .transaction { $0.animation = nil }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            // Claude's guess of its size, once the words rest: the tag alone, a tap away from the six sizes.
            SizeGuessChip(guesser: guesser, look: .compact)
                .padding(.vertical, -10)
                .padding(.leading, -6)
                .padding(.trailing, -12)
        }
        .padding(.leading, FieldRound.words)
        .padding(.trailing, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .contentShape(shape)
        // The whole field takes the tap, not just the line of text.
        .onTapGesture { fieldFocused = true }
    }

    /// The field's outline: a capsule while it is one line; the same corners once a long title wraps.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: height / 2, style: .continuous) }

    /// What's written: the router keeps it, so it stays in the field from page to page.
    private var draft: Binding<String> {
        let router = router
        return Binding(get: { router.draft }, set: { router.draft = $0 }).sized()
    }

    /// Return — wherever the cursor is — or the arrow: the task is added and the field stays, with the keyboard, for
    /// the next one. One change, one motion: the field empties, the row is there and the list makes room for it in the
    /// same frame. With nothing written, Return puts the keyboard away.
    private func submit() {
        let rhythm = once ? nil : rhythm, title = (rhythm?.title ?? words).cut(to: TaskItem.titleMax)
        guard !title.isEmpty else {
            router.draft = ""
            fieldFocused = false
            return
        }
        let size = guesser.taken
        (store.repeats, store.towards) = (rhythm, goals.goal(goal)?.id)
        defer { (store.repeats, store.towards) = (nil, nil) }
        animated(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) {
            add(title, size)
            router.draft = ""
            guesser.clear()
            // (The next one may be for something else.)
            if let goal { (latest, self.goal) = (goal, nil) }
        }
        Haptics.add()
        if let rhythm {
            toaster.show(rhythm.said(from: writesFor, today: clock.today))
        }
        // The arrow adds with the keyboard away too, and then brings it up for the next one.
        if !fieldFocused { fieldFocused = true }
    }

    /// Esc: what was typed is let go.
    private func letGo() {
        router.draft = ""
        goal = nil
        guesser.clear()
        fieldFocused = false
    }

    // MARK: The round button: Speak, or the arrow that adds

    /// Speak, in the row with the field. The arrow that adds stands over it (`adding`).
    @ViewBuilder
    private var trailing: some View {
        if speaks {
            SpeakButton(.compact, size: height)
                // Speaking takes over from the keyboard.
                .simultaneousGesture(TapGesture().onEnded { fieldFocused = false })
                .allowsHitTesting(!hasWords)
                .accessibilityHidden(hasWords)
        } else {
            // No Speak to offer: the arrow waits, gray, for the first word.
            arrow(.ink3, on: .surface3)
                .onTapGesture { fieldFocused = true }
                .accessibilityHidden(true)
        }
    }

    /// The arrow's black disc grows over Speak with the first letter and shrinks away again when the field empties: black
    /// all the way, never a gray in between. (Laid over the whole row, as glass is drawn above what shares its container.
    /// Reduce Motion: a short fade.)
    private var adding: some View {
        Button(action: submit) { arrow(.onPrimary, on: .primaryFill) }
            .buttonStyle(PressScaleStyle())
            .scaleEffect(hasWords || reduceMotion ? 1 : 0.01)
            .opacity(hasWords || !reduceMotion ? 1 : 0)
            .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: hasWords)
            .allowsHitTesting(hasWords)
            .accessibilityLabel(tr("Add task"))
            .accessibilityShowsLargeContentViewer { Label(tr("Add task"), systemImage: "arrow.up") }
            .accessibilityIdentifier("composer.add")
            .accessibilityHidden(!hasWords)
    }

    private func arrow(_ ink: Color, on disc: Color) -> some View {
        Image(systemName: "arrow.up")
            .font(.system(size: (height * 0.36).rounded(), weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: height, height: height)
            .background(disc, in: Circle())
            .contentShape(Circle())
    }
}

/// Over the field: which goal the task is a step towards. All the goals ahead side by side, a tap on one, and it alone is left with
/// a cross to take it back; the others are there again then. `first`: what else there is to say about the task.
struct GoalStrip<First: View>: View {
    let goals: [Goal]
    @Binding var picked: String?
    @ViewBuilder let first: First
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = goals.contains { $0.id == picked } ? goals.filter { $0.id == picked } : goals
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    first
                    if !shown.isEmpty {
                        // (The page they are on, by its own sign.)
                        TabGlyph(.goals, size: 20)
                            .foregroundStyle(picked == nil ? .ink3 : .ink)
                            .padding(.leading, 4)
                            .padding(.trailing, 2)
                            .id(GoalStripStart.sign)
                    }
                    ForEach(shown) { goal in
                        GoalChip(title: goal.title, on: picked == goal.id) { pick(goal.id, proxy) }
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .frame(height: GoalStripStart.height)
        .sensoryFeedback(.selection, trigger: picked)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("A step towards"))
        .accessibilityIdentifier("composer.goals")
    }

    private func pick(_ id: String, _ proxy: ScrollViewProxy) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
            picked = picked == id ? nil : id
            proxy.scrollTo(GoalStripStart.sign, anchor: .trailing)
        }
    }
}

private enum GoalStripStart: Hashable {
    case sign
    static let height: CGFloat = 44
}

/// A goal in the strip, by its name (a long one is cut short); chosen, a shade darker and with a cross.
private struct GoalChip: View {
    let title: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title)
                    .foregroundStyle(on ? .ink : .ink2)
                    .lineLimit(1)
                    .frame(maxWidth: on ? 250 : 168, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                if on { Image(systemName: "xmark").font(.icon(10)).foregroundStyle(.ink3) }
            }
            .font(.token(Tokens.Typography.body, weight: .medium))
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(on ? .chosen : .press, in: Capsule())
            .frame(height: GoalStripStart.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("composer.goal")
    }
}

/// Over the field, once its words say how often: "↻ Every day", "↻ Every day, 30 days". A tap takes it back, and gives it again.
struct RhythmChip: View {
    let rhythm: Rhythm
    let day: DayKey
    let on: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 7) {
                Image(systemName: "repeat").font(.icon(12))
                Text(RunWords.days(rhythm.on(day)) + (rhythm.count.map { ", " + trn($0, "{n} day", "{n} days") } ?? ""))
                    .strikethrough(!on, color: .ink3)
                Image(systemName: on ? "xmark" : "plus").font(.icon(9)).foregroundStyle(.ink3)
            }
            .font(.token(Tokens.Typography.body, weight: .medium))
            .foregroundStyle(on ? .ink : .ink3)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(on ? .chosen : .press, in: Capsule())
            .frame(height: GoalStripStart.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityValue(on ? tr("On") : tr("Off"))
        .accessibilityIdentifier("composer.repeats")
    }
}

/// It is spoken of: it comes a little closer, and Speak's dots wake.
private struct Answers: ViewModifier {
    let call: Int
    let by: CGFloat

    func body(content: Content) -> some View {
        content
            .environment(\.skyMarkWake, call)
            .keyframeAnimator(initialValue: CGFloat(1), trigger: call) { shown, scale in
                shown.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(by, duration: 0.2)
                    SpringKeyframe(1, duration: 0.5, spring: Spring(duration: 0.42, bounce: 0.3))
                }
            }
    }
}

/// A round control that gives a little under the finger.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

extension View {
    /// A bar of the page's own at the bottom, over the end of what scrolls (the bar fades the page under itself).
    /// A plain inset on purpose: iOS 26's `safeAreaBar` loses track of a text field's focus inside it (26.3).
    /// Like the system's bars it grows with the text only so far: past the largest of the standard sizes its round
    /// buttons would crowd the field out. (Said here, around the bar, so the bar's own measures follow it too.)
    ///
    /// `away`: the bar steps aside, as while a row of the list is written in, and the keyboard comes right under the list.
    /// Only the bar itself is seen going, right where it stood; the room it leaves changes at once. Were that room animated,
    /// the list would be cut short for as long, and the rows lower down would vanish before the keyboard is there to cover
    /// them.
    func bottomBar<Bar: View>(away: Bool = false, @ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            // (With its foot on the room's own: with none left the bar would drop by its height, over the pages' row.)
            ZStack(alignment: .bottom) {
                if !away {
                    bar()
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .pageGround(nil)
                        .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.fast)))
                }
            }
        }
    }
}
