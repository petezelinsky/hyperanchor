import SwiftUI
import UIKit

/// Focus: the whole screen for one task (the web's FocusPanel). The task is a card, a row of the list grown large (its
/// box and its words) lying on a deck whose edges are the tasks still waiting, with the two ways on right under it. Ticking it draws the
/// tick and crosses the words out, then the card turns to dust while the next one rises into its place; Later slips it to the back.
/// The bar has the way out, where the day stands, and the timer's clock. There is nothing else: the rest of the screen is air, with a
/// round running too (`FocusTimer`, `FocusSign`). Leaving says how many were done here.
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

    /// Put off for later: at the back of the queue, in the order they were put off.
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
    /// A key was pressed here, so there is a keyboard (key hints show on iPad).
    @State private var keysUsed = false
    /// The optional timer: its clock in the bar, and, open, in the place of the card.
    @State private var timer = FocusClock()
    /// The message that the time is up, while it stands at the foot.
    @State private var upNote: UUID?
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
            FocusBar(done: done, total: all.count, finished: queue.isEmpty, clock: timer, leave: leave)
            // With the timer open the screen is the timer's; the card comes back as soon as it closes.
            stage(queue: queue, done: done, total: all.count)
                .opacity(timer.open ? 0 : 1)
                .animation(.easeOut(duration: timer.open ? 0.1 : Tokens.Motion.base).delay(timer.open ? 0 : 0.1), value: timer.open)
                .allowsHitTesting(!timer.open)
                .accessibilityHidden(timer.open)
        }
        .background { FocusTimer(clock: timer) }
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: queue.isEmpty)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.base), value: finished)
        .background { Color.surface.ignoresSafeArea() }
        .background {
            FocusKeys(active: !timer.open && !router.showSpeak, timer: false, press: key)
                .accessibilityHidden(true)
        }
        .overlay { DustLayer(clouds: clouds, crossed: crossed, gone: settled) }
        // Messages (an error, an undo).
        .overlay(alignment: .bottom) { if !leaving { ToastOverlay(bottom: timer.open ? 80 : 20) } }
        // Focus covers the page, so it asks for itself.
        .modifier(ShakeToUndo(free: !timer.open))
        .readsHardwareKeyboard(used: keysUsed)
        // Said as focus starts to close, whoever closes it, on the page under it: there it already stands as the page shows.
        .onChange(of: router.focus) { _, open in
            guard !open else { return }
            leaving = true
            takeNoteBack()
            let done = doneHere.count { $0 == finishing || store.task($0)?.done == true }
            if done > 0 { toaster.show(trn(done, "{n} done in focus.", "{n} done in focus.")) }
        }
        .onAppear(perform: comeOut)
        .onDisappear {
            timer.stop()
            model.focusHere = nil
            LiveFocus.shared.show(nil)
        }
        .onChange(of: outside, initial: true) { _, now in LiveFocus.shared.show(now) }
        .onChange(of: timer.end) { _, end in
            tellRound()
            if end != nil { model.offer(.round) }
        }
        // The time is up: said at the foot until it is answered, or the next task or round begins.
        .onChange(of: timer.over) { _, over in
            guard over else { return takeNoteBack() }
            upNote = toaster.keep(tr("Time’s up"), action: tr("{n} more min", ["n": num(5)])) { timer.start(minutes: 5) }
        }
        .onChange(of: model.reminders.permission) { _, _ in tellRound() }
        // Everything is done: the round has nothing left to be for.
        .onChange(of: finished) { _, all in if all { timer.stop() } }
        // Space from the app's own key commands, for a moment when the screen doesn't hold the keyboard (after a menu).
        .onChange(of: router.focusCompleteRequest) { _, _ in
            guard !timer.open else { return }
            keysUsed = true
            finishTop()
        }
        // Another day (today after midnight): its own queue.
        .onChange(of: day) { _, _ in
            later = []
            sinking = nil
        }
        .accessibilityAction(.escape) { if timer.open { timer.open = false } else { leave() } }
    }

    // MARK: The stage

    private func stage(queue: [TaskItem], done: Int, total: Int) -> some View {
        GeometryReader { geo in
            ScrollView(.vertical) {
                content(queue: queue, done: done, total: total)
                    .padding(.horizontal, regular ? 40 : 16)
                    .padding(.top, regular ? 0 : 16)
                    // (A little over the middle: there the eye looks for it.)
                    .padding(.bottom, regular ? 40 : 64)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The deck, and the two ways on right under it; when nothing is left, where things stand. While the last card turns to dust everything
    /// keeps its place: what goes only fades.
    private func content(queue: [TaskItem], done: Int, total: Int) -> some View {
        let finished = queue.isEmpty && !clearing
        // (the cards under the top one show below it, 20 points: what comes next keeps clear of them)
        return VStack(spacing: regular ? 48 : 40) {
            if !finished {
                FocusDeck(cards: Array(queue.prefix(3)), finishing: finishing, sinking: sinking, uncovered: uncovered,
                          position: tr("Task {n} of {total}", ["n": num(min(done + 1, total)), "total": num(total)]), spoken: $spoken,
                          tick: { finish($0) }, later: queue.count > 1 ? { putOff($0) } : nil, placed: { topFrame = $0 })
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
                FocusActions(canPutOff: queue.count > 1, done: finishTop, later: putOffTop)
                    .opacity(queue.isEmpty ? 0 : 1)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            } else if total > 0 {
                AllDone(isToday: day == clock.today, spoken: $spoken, back: leave)
                    .transition(arriving)
            } else {
                Text(tr("Nothing is planned for this day."))
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink2)
                    .multilineTextAlignment(.center)
            }
        }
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
        case .speak: if model.keyboard.speakOffered { router.speak() }
        case .undo: undo()
        case .leave: leave()
        case .longer, .shorter, .start: break
        }
    }

    // MARK: The queue

    /// What focus works through: the day's open tasks in the list's order, those put off last. A task just ticked stays
    /// on top while its tick plays.
    private func queue(_ all: [TaskItem]) -> [TaskItem] {
        let open = TaskSorting.inOrder(all.filter { !$0.done || $0.id == finishing })
        let deferred = later.compactMap { id in open.first { $0.id == id } }
        let next = open.filter { !later.contains($0.id) }
        // (started on a task, it begins with that one)
        return next.filter { $0.id == router.focusFirst } + next.filter { $0.id != router.focusFirst } + deferred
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
        timer.goPast()
        doneHere.insert(task.id)
        finishing = task.id
        UIAccessibility.post(notification: .announcement, argument: tr("“{title}” is done", ["title": task.title]))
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
        timer.goPast()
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

    // MARK: Outside the app

    /// What the Lock Screen and the Dynamic Island show of it.
    private var outside: LiveFocus.State? {
        let all = store.tasks(on: day)
        guard !all.isEmpty else { return nil }
        let queue = queue(all), waiting = Set(queue.map(\.id)), done = all.count { $0.done && !waiting.contains($0.id) }
        var round: ClosedRange<Date>?
        if let start = timer.started, let end = timer.end { round = start...end }
        guard let top = queue.first else { return .init(id: "", title: "", n: all.count, count: all.count, finished: true) }
        return .init(id: top.id, title: top.title, done: finishing == top.id, n: min(done + 1, all.count), count: all.count, round: round)
    }

    private func takeNoteBack() {
        if let upNote { toaster.dismiss(upNote) }
        upNote = nil
    }

    /// A phone in the pocket says that the round is up.
    private func tellRound() { model.reminders.round(until: timer.end, minutes: timer.minutes, task: current.first?.title) }

    /// Its buttons there do what they do here. (Nobody is looking: no tick is drawn, and no dust.)
    private func comeOut() {
        if let round = LiveFocus.shared.state?.round, round.upperBound > .now, !timer.running { timer.goOn(round) }
        model.focusHere = { act, id in
            guard let task = store.task(id), !task.done, finishing == nil else { return }
            switch act {
            case .done:
                doneHere.insert(id)
                store.toggle(id)
            case .later: later = later.filter { $0 != id } + [id]
            }
            LiveFocus.shared.show(outside)
        }
    }

    // MARK: Leaving

    private func leave() {
        router.focus = false
    }
}

/// Later and Done, two capsules side by side under the card, no wider than they need to be; with their keys on a keyboard.
private struct FocusActions: View {
    let canPutOff: Bool
    let done: () -> Void
    let later: () -> Void
    @Environment(\.showsKeyHints) private var keyHints

    var body: some View {
        // (One under the other where the words wouldn't fit whole: the largest text sizes.)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if canPutOff { laterButton }
                doneButton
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
                Label(tr("Done"), systemImage: "checkmark")
                if keyHints { KeyHint(key: tr("Space"), tone: .onPrimary) }
            }
        }
        .buttonStyle(PrimaryButtonStyle(fill: false))
        .accessibilityLabel(tr("Done"))
        // (which a check gives a button by itself)
        .accessibilityRemoveTraits(.isSelected)
        .accessibilityIdentifier("focus.done")
    }

    private var laterButton: some View {
        Button(action: later) {
            HStack(spacing: 8) {
                Text(tr("Later"))
                if keyHints { KeyHint(key: "→") }
            }
        }
        .buttonStyle(SecondaryButtonStyle(fill: false))
        .accessibilityLabel(tr("Later"))
        .accessibilityHint(tr("Puts the task at the end of the queue"))
        .accessibilityIdentifier("focus.later")
    }
}

/// The way back once everything is done. It comes up about where Done was, so at first it doesn't answer: a second
/// tap meant for Done never leaves the page.
private struct BackButton: View {
    let action: () -> Void
    @State private var answers = false

    var body: some View {
        Button(tr("Back to the list"), action: action)
            .buttonStyle(PrimaryButtonStyle(fill: false))
            .allowsHitTesting(answers)
            .task {
                try? await Task.sleep(for: .milliseconds(400))
                answers = true
            }
            .accessibilityIdentifier("focus.back")
    }
}

/// Everything is done: where things stand, plainly, with the way back under it.
private struct AllDone: View {
    let isToday: Bool
    var spoken: AccessibilityFocusState<String?>.Binding
    let back: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(tr(isToday ? "That was the last one." : "Everything on this day is done."))
                .font(.token(Tokens.Typography.title2, weight: .semibold))
                .tracking(-0.02 * Tokens.Typography.title2.size)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(spoken, equals: FocusView.finished)
            Text(tr(isToday ? "Today’s list is finished." : "Nothing is left open here."))
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink2)
                .padding(.top, 4)
            BackButton(action: back)
                .padding(.top, 24)
        }
        .multilineTextAlignment(.center)
    }
}
