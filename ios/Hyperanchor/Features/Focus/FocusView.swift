import SwiftUI
import UIKit

/// Focus: the whole screen for one task (the web's FocusPanel). The task is a card, a row of the list grown large (its
/// box and its words) lying on a deck whose edges are the tasks still waiting. Ticking it draws the tick and crosses
/// the words out, then the card turns to dust while the next one rises into its place; Later slips it to the back. Where
/// the day stands sits in the bar above; a thought that comes up goes on the line at the foot, kept for later without
/// leaving. Leaving says how many were done here. On iPhone the timer stands right under the card it times, and Done
/// and Later are two capsules of one width at the foot of the screen, under the thumb (once all is done, the way back
/// stands there); on iPad the timer sits in the bar and Done and Later under the deck, as on the web.
struct FocusView: View {
    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.displayScale) private var displayScale

    /// Put off for later: at the back of the queue, in the order they were put off (thoughts jotted down too).
    @State private var later: [String] = []
    /// Ticked just now: the card stays on top while its tick plays, then turns to dust.
    @State private var finishing: String?
    /// Put off beyond the deck: sinking behind it (with Reduce Motion, any card put off: fading).
    @State private var sinking: TaskItem?
    @State private var clouds: [Dust] = []
    @State private var uncovered: FocusDeck.Uncovered?
    /// The last card is turning to dust: its room stays, and the closing words come once its edge has crossed it.
    @State private var clearing = false
    /// Where the card on top lies on the screen.
    @State private var topFrame: CGRect = .zero
    /// Tasks finished here, for the word on leaving (it counts those that weren't opened again).
    @State private var doneHere: Set<String> = []
    /// Focus is closing: messages show on the page under it from now on.
    @State private var leaving = false
    @State private var thought = ""
    /// "Added for later", said on the line itself for a moment.
    @State private var kept = 0
    @FocusState private var capturing: Bool
    /// A key was pressed here, so there is a keyboard (key hints show on iPad).
    @State private var keysUsed = false
    @State private var bottomInset: CGFloat = 0
    /// How tall the foot is (the buttons on iPhone, the line for a thought): messages show above it.
    @State private var foot: CGFloat = 0
    /// The optional timer: its clock in the bar, its line round the card in hand.
    @State private var timer = FocusClock()
    /// VoiceOver moves on to the card that comes up (or to the finish).
    @AccessibilityFocusState private var spoken: String?

    private var day: DayKey { router.selected }
    private var regular: Bool { sizeClass == .regular }
    /// Where VoiceOver goes when nothing is left.
    fileprivate static let finished = "focus.finished"

    var body: some View {
        let all = store.tasks(on: day)
        let queue = queue(all)
        let waiting = Set(queue.map(\.id))
        let done = all.count { $0.done && !waiting.contains($0.id) }
        let finished = queue.isEmpty && !clearing

        VStack(spacing: 0) {
            FocusBar(done: done, total: all.count, finished: queue.isEmpty, clock: timer, timer: regular, leave: leave)
            stage(queue: queue, done: done, total: all.count)
            VStack(spacing: 0) {
                // iPhone: what there is to press, always in this one place under the thumb. While a thought is being
                // written it takes no room and doesn't show, but it stays on the line and goes up and down with it: put
                // in anew, it would stand at the foot at once, with the line and the keyboard still passing over it.
                if !regular, !all.isEmpty {
                    ZStack {
                        if finished {
                            BackButton(fill: true, action: leave)
                                .transition(arriving)
                        } else {
                            // (the dial's glass lies right over them: seen through it, they would cloud its figures)
                            FocusActions(canPutOff: queue.count > 1, fill: true, done: finishTop, later: putOffTop)
                                .opacity(queue.isEmpty || timer.dialing ? 0 : 1)
                                .transition(.asymmetric(insertion: .opacity, removal: .identity))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .frame(height: capturing ? 0 : nil, alignment: .bottom)
                    .animation(reduceMotion ? Motion.reduced : capturing ? Motion.exit : Motion.out()) { $0.opacity(capturing ? 0 : 1) }
                    .allowsHitTesting(!capturing)
                    .accessibilityHidden(capturing)
                }
                ThoughtLine(text: $thought, capturing: $capturing, kept: kept > 0, regular: regular, submit: jot)
            }
            .padding(.bottom, bottomInset > 80 ? 8 : max(0, (regular ? 32 : 16) - bottomInset))
            // It keeps its size from the largest text sizes on, as Day's bar does: the room goes to the task's words.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: capturing)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: timer.dialing)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: queue.isEmpty)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.base), value: finished)
        .background {
            Color.canvas
                .ignoresSafeArea()
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        }
        .background {
            FocusKeys(active: !capturing && !timer.dialing && !router.showSpeak, press: key)
                .accessibilityHidden(true)
        }
        .overlay { DustLayer(clouds: clouds, crossed: crossed, gone: settled) }
        // Messages (an error, an undo) show above the foot, and come down with it when the buttons step aside.
        .overlay(alignment: .bottom) {
            if !leaving {
                ToastOverlay(bottom: foot + 12)
                    .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: foot)
            }
        }
        // Focus covers the page, so it asks for itself.
        .modifier(ShakeToUndo(free: !timer.dialing))
        .readsHardwareKeyboard(used: keysUsed)
        // Said as focus starts to close, whoever closes it, on the page under it: there it already stands as the page shows.
        .onChange(of: router.focus) { _, open in
            guard !open else { return }
            leaving = true
            let done = doneHere.count { $0 == finishing || store.task($0)?.done == true }
            if done > 0 { toaster.show("\(done) done in focus.") }
        }
        .onDisappear { timer.stop() }
        // Space and N from the app's own key commands, for a moment when the screen doesn't hold the keyboard (after a menu).
        .onChange(of: router.focusCompleteRequest) { _, _ in
            guard !timer.dialing else { return }
            keysUsed = true
            finishTop()
        }
        .onChange(of: router.focusCaptureRequest) { _, _ in
            guard !timer.dialing else { return }
            keysUsed = true
            capturing = true
        }
        // Another day (today after midnight): its own queue.
        .onChange(of: day) { _, _ in
            later = []
            sinking = nil
        }
        .task(id: kept) {
            guard kept > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { kept = 0 }
        }
        // Writing the next thought: the line stops saying the last one was kept.
        .onChange(of: thought) { _, now in
            if !now.isEmpty { kept = 0 }
        }
        .accessibilityAction(.escape) { leave() }
    }

    // MARK: The stage

    private func stage(queue: [TaskItem], done: Int, total: Int) -> some View {
        GeometryReader { geo in
            ScrollView(.vertical) {
                content(queue: queue, done: done, total: total)
                    .padding(.horizontal, regular ? 40 : 16)
                    .padding(.top, regular ? 0 : 16)
                    .padding(.bottom, regular ? 40 : 16)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    // A tap anywhere above the line while a thought is being written puts the keyboard away (what's
                    // written stays).
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { if capturing { capturing = false } })
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    /// The deck, with the timer under it on iPhone and the two ways on under it on iPad; when nothing is left, where
    /// things stand. While the last card turns to dust everything keeps its place: what goes only fades.
    private func content(queue: [TaskItem], done: Int, total: Int) -> some View {
        let finished = queue.isEmpty && !clearing
        let timed = timer.running || timer.over
        // (the cards under the top one show below it, 20 points: what comes next keeps clear of them)
        return VStack(spacing: regular ? 48 : 44) {
            if !finished {
                FocusDeck(cards: Array(queue.prefix(3)), finishing: finishing, sinking: sinking, uncovered: uncovered, clock: timer,
                          position: "Task \(min(done + 1, total)) of \(total)", spoken: $spoken,
                          tick: { finish($0) }, later: queue.count > 1 ? { putOff($0) } : nil, placed: { topFrame = $0 })
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            } else if total > 0 {
                AllDone(isToday: day == clock.today, spoken: $spoken, back: regular ? { leave() } : nil)
                    .transition(arriving)
            } else {
                Text("Nothing is planned for this day.")
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink2)
                    .multilineTextAlignment(.center)
            }
            if regular, !finished {
                // The two ways on under the deck (the box on the card finishes the task too).
                FocusActions(canPutOff: queue.count > 1, fill: false, done: finishTop, later: putOffTop)
                    .opacity(queue.isEmpty ? 0 : 1)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            } else if !regular, !finished || timed {
                // iPhone: the timer under the card it times (its round runs round the card). Once all is done, a round
                // still running (or just over) stays in sight, and says when it is up.
                FocusTimer(clock: timer, prominent: true)
                    .opacity(queue.isEmpty && !timed ? 0 : 1)
                    .transition(.asymmetric(insertion: .opacity, removal: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94))))
            }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.base), value: timed)
    }

    /// The closing words and the way back: a few points up as they show.
    private var arriving: AnyTransition {
        .asymmetric(insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)), removal: .opacity)
    }

    /// A key from a keyboard (FocusKeys).
    private func key(_ key: FocusKeys.Key) {
        keysUsed = true
        switch key {
        case .done: finishTop()
        case .later: putOffTop()
        case .jot: capturing = true
        case .speak: if model.keyboard.speakOffered { router.speak() }
        case .undo: undo()
        case .leave: leave()
        }
    }

    // MARK: The queue

    /// What focus works through: the day's open tasks in the list's order, those put off last. A task just ticked stays
    /// on top while its tick plays.
    private func queue(_ all: [TaskItem]) -> [TaskItem] {
        let open = TaskSorting.inOrder(all.filter { !$0.done || $0.id == finishing })
        let deferred = later.compactMap { id in open.first { $0.id == id } }
        return open.filter { !later.contains($0.id) } + deferred
    }

    private var current: [TaskItem] { queue(store.tasks(on: day)) }

    // MARK: Done

    private func finishTop() {
        if let top = current.first { finish(top) }
    }

    /// Ticks the task (Undo can take it back): the tick draws and the words are crossed out, then the card turns to dust
    /// and the next one rises into its place.
    private func finish(_ task: TaskItem) {
        guard finishing == nil, store.task(task.id)?.done == false, current.first?.id == task.id else { return }
        Haptics.done()
        doneHere.insert(task.id)
        finishing = task.id
        UIAccessibility.post(notification: .announcement, argument: "“\(task.title)” is done")
        Task {
            // The tick draws itself first: the list under focus takes a moment to follow, and so does the card's picture.
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 200))
            guard finishing == task.id else { return }
            if store.task(task.id)?.done == false { store.toggle(task.id) }
            turnToDust(task.id, await dust(of: task))
        }
    }

    /// ⌘Z takes the last action back, as on the page. A tick still being drawn, which the list hasn't heard of yet, just
    /// comes off again.
    private func undo() {
        if let id = finishing, store.task(id)?.done == false {
            finishing = nil
            doneHere.remove(id)
        } else {
            model.keyboard.undo()
        }
    }

    private func turnToDust(_ id: String, _ cloud: Dust?) {
        guard finishing == id else { return }
        withTransaction(Transaction(animation: reduceMotion ? nil : Motion.travel)) {
            finishing = nil
            // (opened again while it was being ticked: it stays)
            if var cloud, store.task(id)?.done == true {
                cloud.frame.origin = topFrame.origin
                clouds.append(cloud)
                clearing = current.isEmpty
                if !reduceMotion { uncovered = current.first.map { .init(task: $0.id, dust: cloud.id) } }
            }
        }
        if !clearing { speakNext() }
    }

    /// The edge has crossed a finished card: if it was the last one, the closing words can take its room.
    private func crossed(_ cloud: Dust) {
        guard clearing, clouds.last?.id == cloud.id else { return }
        clearing = false
        speakNext()
    }

    private func settled(_ cloud: Dust) {
        // (a card that fades crosses and goes in one frame)
        crossed(cloud)
        clouds.removeAll { $0.id == cloud.id }
    }

    /// The card as it is when it goes (its face, its box ticked, its words crossed out), as a picture cut into dots. It is
    /// drawn here and cut up away from the main thread.
    private func dust(of task: TaskItem) async -> Dust? {
        let frame = topFrame
        guard frame.width > 4, frame.height > 4 else { return nil }
        // A picture of a very tall card is drawn a little coarser (it's coming apart anyway).
        let scale = min(displayScale, (1_500_000 / (frame.width * frame.height)).squareRoot())
        let card = FocusCardFace(task: task, finished: true)
            .frame(width: frame.width, height: frame.height, alignment: .top)
            .background { FocusCardSurface(depth: 0) }
            .environment(\.colorScheme, colorScheme)
            .environment(\.palette, palette)
            .environment(\.dynamicTypeSize, typeSize)
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.legibilityWeight, legibilityWeight)
            .environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: card)
        renderer.scale = scale
        renderer.isOpaque = false
        renderer.proposedSize = ProposedViewSize(frame.size)
        guard let image = renderer.cgImage else { return nil }
        let face = colorScheme == .dark ? Tokens.surface.dark : Tokens.surface.light
        let reduced = reduceMotion
        return await Task.detached(priority: .userInitiated) {
            Dust(image: image, scale: scale, frame: frame, face: face, reduced: reduced)
        }.value
    }

    // MARK: Later

    private func putOffTop() {
        if let top = current.first { putOff(top) }
    }

    /// Slips the card to the back of the deck (behind it, when more are waiting than the deck shows).
    private func putOff(_ task: TaskItem) {
        let queue = current
        guard finishing == nil, !task.done, queue.count > 1, queue.first?.id == task.id else { return }
        Haptics.move()
        let sinks = queue.count > 3 || reduceMotion
        withAnimation(reduceMotion ? nil : Motion.travel) {
            later = later.filter { $0 != task.id } + [task.id]
            if sinks { sinking = task }
        }
        if sinks {
            Task {
                try? await Task.sleep(for: .milliseconds(420))
                if sinking?.id == task.id { sinking = nil }
            }
        }
        speakNext()
    }

    /// VoiceOver: on to the card that came up, or to the finish.
    private func speakNext() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            spoken = current.first?.id ?? Self.finished
        }
    }

    // MARK: A thought for later

    /// Adds the task on this day without leaving focus; it waits at the back of the queue. The line itself says it's kept.
    private func jot() {
        let title = thought.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        Haptics.add()
        let task = store.create(title: title.cut(to: TaskItem.titleMax), date: day)
        store.rememberAdded([task.id])
        later.append(task.id)
        thought = ""
        kept += 1
        UIAccessibility.post(notification: .announcement, argument: "Added for later")
    }

    // MARK: Leaving

    private func leave() {
        router.focus = false
    }
}

/// Done and Later, two capsules of the app's own. On iPhone they share the foot of the screen (`fill`), Done, the
/// prominent one, on the right where the thumb rests; on iPad they stand under the deck, with their keys on a keyboard.
private struct FocusActions: View {
    let canPutOff: Bool
    let fill: Bool
    let done: () -> Void
    let later: () -> Void
    @Environment(\.showsKeyHints) private var keyHints

    var body: some View {
        // Side by side; one under the other where the words wouldn't fit whole (the largest text sizes).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if fill, canPutOff { laterButton }
                doneButton
                if !fill, canPutOff { laterButton }
            }
            VStack(spacing: 10) {
                doneButton
                if canPutOff { laterButton }
            }
        }
    }

    private var doneButton: some View {
        Button(action: done) {
            HStack(spacing: 8) {
                Label("Done", systemImage: "checkmark")
                if keyHints { KeyHint(key: "Space", tone: .onPrimary) }
            }
        }
        .buttonStyle(PrimaryButtonStyle(fill: fill))
        .accessibilityLabel("Done")
        .accessibilityIdentifier("focus.done")
    }

    private var laterButton: some View {
        Button(action: later) {
            HStack(spacing: 8) {
                Text("Later")
                if keyHints { KeyHint(key: "→") }
            }
        }
        .buttonStyle(SecondaryButtonStyle(fill: fill))
        .accessibilityLabel("Later")
        .accessibilityHint("Puts the task at the end of the queue")
        .accessibilityIdentifier("focus.later")
    }
}

/// The way back once everything is done. On iPhone it comes up where Done was, so at first it doesn't answer: a second
/// tap meant for Done never leaves the page.
private struct BackButton: View {
    let fill: Bool
    let action: () -> Void
    @State private var answers = false

    var body: some View {
        Button("Back to the list", action: action)
            .buttonStyle(PrimaryButtonStyle(fill: fill))
            .allowsHitTesting(answers)
            .task {
                try? await Task.sleep(for: .milliseconds(400))
                answers = true
            }
            .accessibilityIdentifier("focus.back")
    }
}

/// The line at the foot: a thought that comes up on the way is written down here and kept for later, without leaving. It
/// is the field new tasks are written in on the Day page: one line that grows with a longer thought, and Return keeps it
/// (so does the arrow that shows once there are words) and leaves the keyboard up for the next one. Return on an empty
/// line puts the keyboard away. When the thought is kept, the line says so itself for a moment.
private struct ThoughtLine: View {
    @Binding var text: String
    var capturing: FocusState<Bool>.Binding
    let kept: Bool
    let regular: Bool
    let submit: () -> Void

    @Environment(\.showsKeyHints) private var keyHints
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// One line of it, growing with the text.
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 44

    var body: some View {
        let focused = capturing.wrappedValue
        let hasWords = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        HStack(spacing: 10) {
            ZStack {
                if kept {
                    Image(systemName: "checkmark")
                        .font(.icon(11))
                        .foregroundStyle(.ink)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.6)))
                } else {
                    Image(systemName: Icon.plus)
                        .font(.icon(13))
                        .foregroundStyle(focused ? .ink2 : .ink3)
                        .transition(.opacity)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            ComposerField(text: $text, style: regular ? .footnote : .callout, spoken: "Add a task for later",
                          hint: "Return keeps the thought and the field for the next one", identifier: "focus.capture",
                          onReturn: { if hasWords { submit() } else { capturing.wrappedValue = false } },
                          // Esc while typing leaves the line, not focus (as on the web).
                          onEscape: { capturing.wrappedValue = false })
                .focused(capturing)
                .overlay(alignment: .leading) { prompt }
        }
        .padding(.vertical, 10)
        .padding(.leading, 16)
        // (always room for the arrow: the words don't move when it shows)
        .padding(.trailing, height)
        .frame(minHeight: height)
        .modifier(ThoughtSurface(focused: focused, shape: RoundedRectangle(cornerRadius: height / 2, style: .continuous)))
        .onTapGesture { capturing.wrappedValue = true }
        .overlay(alignment: .bottomTrailing) {
            // Level with the last line.
            ZStack {
                if hasWords {
                    arrow.transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                } else if keyHints, !focused {
                    KeyHint(key: "N").allowsHitTesting(false)
                }
            }
            .frame(width: height, height: height)
        }
        .frame(maxWidth: regular ? 400 : .infinity)
        .padding(.horizontal, regular ? 12 : 16)
        .animation(Motion.out(Tokens.Motion.fast), value: focused)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: kept)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: hasWords)
    }

    /// What the empty line says: what it is for, or that the thought just written is kept. In its place the moment the
    /// line is empty (it never fades or slides in there); the word that it is kept fades back into what it is for.
    private var prompt: some View {
        Text(kept ? "Added for later" : "Jot something down for later")
            .font(regular ? .footnote : .callout)
            .foregroundStyle(kept ? .ink : .ink3)
            .lineLimit(1)
            // Large text: a little smaller rather than cut off.
            .minimumScaleFactor(0.7)
            .contentTransition(.opacity)
            .animation(kept ? nil : Motion.out(Tokens.Motion.fast), value: kept)
            .opacity(text.isEmpty ? 1 : 0)
            .transaction { $0.animation = nil }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var arrow: some View {
        Button(action: submit) {
            Image(systemName: "arrow.up")
                .font(.icon(13))
                .foregroundStyle(.onPrimary)
                .frame(width: height - 14, height: height - 14)
                .background(.primaryFill, in: Circle())
                .frame(width: height, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("Add for later")
        .accessibilityIdentifier("focus.capture.add")
    }
}

/// The line's surface: on iOS 26 glass; before it, and with Reduce Transparency, the web's quiet line, white with a
/// hairline while it's being typed in.
private struct ThoughtSurface: ViewModifier {
    let focused: Bool
    /// A capsule while it is one line; the same corners once a longer thought wraps.
    let shape: RoundedRectangle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content.background { shape.fill(focused ? Color.surface : .clear).strokeBorder(focused ? Color.line2 : .clear, lineWidth: 1) }
            }
        }
        .contentShape(shape)
    }
}

/// Everything is done: where things stand, plainly; on iPad with the way back under it (iPhone has it at the foot).
private struct AllDone: View {
    let isToday: Bool
    var spoken: AccessibilityFocusState<String?>.Binding
    let back: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Text(isToday ? "That was the last one." : "Everything on this day is done.")
                .font(.token(Tokens.Typography.title2, weight: .semibold))
                .tracking(-0.02 * Tokens.Typography.title2.size)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(spoken, equals: FocusView.finished)
            Text(isToday ? "Today’s list is finished." : "Nothing is left open here.")
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink2)
                .padding(.top, 4)
            if let back {
                BackButton(fill: false, action: back)
                    .padding(.top, 24)
            }
        }
        .multilineTextAlignment(.center)
    }
}
