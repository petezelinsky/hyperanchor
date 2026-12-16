import SwiftUI
import UIKit

/// Speak on iPad, in a window at least 768 × 500 points (VoiceScreen.tsx on a computer). The starry sky listens near
/// the top, the words said come into focus under it one by one, and the next step is a row of round buttons at the
/// foot. Once the person stops, clouds drift through the stars while the words are written down and the tasks found;
/// then the stars flare, the sky steps up and gets smaller, and the words said become the tasks, in cards right under
/// it: each title flies in from where it was said, and its day from the word that named it. Typing takes the sky's
/// place, and the tasks it finds come into focus where the typing was. With today's AI tokens used up the sky dims
/// and the screen says when speaking is back. "Type instead" is in the corner.
/// VoiceOver follows each step with its focus: Done as listening starts, Add as the tasks come, Keep when it asks.
/// With Reduce Motion nothing drifts, sparkles or flies (the stars only brighten and dim, the tasks simply appear).
struct SkyStage: View {
    @Bindable var model: SpeakModel
    /// The whole window, and what the status bar, the home indicator and the keyboard take of it.
    let window: CGSize
    let insets: EdgeInsets
    let today: DayKey
    let add: () -> Void
    let writeInstead: () -> Void
    let openSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var wordSize: CGFloat = 22
    @AccessibilityFocusState private var focus: Focus?
    @FocusState private var typingFocused: Bool
    @State private var waited = false
    @State private var places = LandingPlaces()
    @State private var run = LandingRun()
    @State private var landed: Set<UUID> = []

    private enum Focus: Hashable {
        case done, add, more, keep, again, retry, review, newTask, cancel
    }

    /// The step the screen is at: what its buttons are for (the foot is drawn anew for each).
    enum Step: Hashable {
        case ask, listen, work, act, type, rest, idle
    }

    // MARK: Layout (the web's numbers, in points of the whole window)

    private var height: CGFloat { window.height }
    /// Where the sky starts: 13.8% down.
    private var top: CGFloat { (0.138 * height).rounded() }
    /// The sky: as large as leaves room under it for three lines of words above the foot, 400 at most.
    private var sky: CGFloat { max(120, min(400, 0.445 * height, (height - top - 222) / 1.07)).rounded() }
    /// The keyboard, when it's up (the home indicator alone is far smaller).
    private var keyboard: CGFloat { insets.bottom > 100 ? insets.bottom : 0 }
    /// How far the foot's lower edge is from the window's: clear of the home indicator, and of the keyboard.
    private var footBottom: CGFloat { max(66, insets.bottom + 16, keyboard > 0 ? keyboard + 12 : 0) }
    /// Where the words said start.
    private var wordsTop: CGFloat { (top + sky * 1.07).rounded() }

    private var step: Step {
        if model.confirming { return .ask }
        if model.phase == .listening { return .listen }
        if model.busy || model.hearing { return .work }
        if model.review, !model.drafts.isEmpty { return .act }
        if model.typing { return .type }
        if model.resting { return .rest }
        return .idle
    }

    var body: some View {
        let current = step
        ZStack(alignment: .topLeading) {
            if model.typing {
                // typed tasks take the box's place once they're found
                if !(model.review && !model.drafts.isEmpty) { typingBox }
            } else {
                skyLayer
                note
                wordsLayer
            }
            if model.review, !model.drafts.isEmpty { rows }
            foot(current)
            typeInstead
            if !run.flights.isEmpty {
                LandingFlights(run: run, places: places, wordSize: wordSize)
            }
            escape
        }
        .frame(width: window.width, height: window.height, alignment: .topLeading)
        .coordinateSpace(.named(SkySpace.name))
        .onAppear { follow(current, from: nil) }
        .onChange(of: current) { before, now in follow(now, from: before) }
        .onChange(of: model.fresh) { _, fresh in arrive(fresh) }
        .task(id: model.busy || model.hearing) {
            // writing down or finding the tasks takes long: a way out shows
            waited = false
            guard model.busy || model.hearing else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { waited = true }
        }
        .onChange(of: model.typeFocus) {
            // the box appears with the change that asks for it: it takes the keyboard on the next turn
            DispatchQueue.main.async { typingFocused = true }
        }
    }

    /// `content` in the band of the window from `y` down to `bottom` points above its lower edge.
    private func band<Content: View>(y: CGFloat, bottom: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: window.width, height: max(0, height - y - bottom), alignment: .top)
            .padding(.top, y)
            .frame(width: window.width, height: height, alignment: .top)
    }

    // MARK: The sky and the words

    /// The sky: it opens from its middle; beside the tasks it is smaller (the engine) and higher (here).
    private var skyLayer: some View {
        let lifted = model.lifted
        return SkyView(mode: model.skyMode, size: lifted ? 0.54 : 1, listen: { [model] in model.skyBands() })
            .frame(width: sky, height: sky)
            .offset(x: ((window.width - sky) / 2).rounded(), y: top + (lifted ? -0.29 * sky : 0))
            .animation(reduceMotion ? Motion.reduced : .timingCurve(0.65, 0, 0.15, 1, duration: 0.85), value: lifted)
            .allowsHitTesting(false)
    }

    /// Under the sky, only when time matters: few tokens left, then the last seconds counted down.
    private var note: some View {
        Text(model.note)
            .font(.token(Tokens.Typography.footnote))
            .monospacedDigit()
            .foregroundStyle(Color.ink3)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .frame(width: window.width)
            .offset(y: top + sky - 6)
    }

    /// What was said, word by word (or what went wrong, or what to do); once the tasks are found it becomes them, and
    /// the words that became nothing fade.
    private var wordsLayer: some View {
        let room = max(0, height - wordsTop - 126)
        return band(y: wordsTop, bottom: 126) {
            words(room: room)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 640)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
        }
        .opacity(model.lifted ? 0 : 1)
        .animation(.easeInOut(duration: 0.25), value: model.lifted)
        .accessibilityHidden(model.lifted)
        .accessibilityIdentifier("speak.words")
    }

    @ViewBuilder
    private func words(room: CGFloat) -> some View {
        let sure = Landing.words(model.said)
        let all = sure + Landing.words(model.saying)
        if model.resting {
            // today's tokens are used up: said once, calmly, with when speaking is back
            VStack(spacing: 6) {
                Text(VoiceCopy.usedUp)
                    .font(.token(Tokens.Typography.headline))
                    .foregroundStyle(Color.ink)
                Text(VoiceCopy.untilThen)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(Color.ink3)
            }
            .transition(.opacity)
        } else if let problem = model.problem, model.phase != .listening {
            Text(problem.message)
                .font(.token(Tokens.Typography.headline))
                .foregroundStyle(Color.ink2)
                .transition(.opacity)
        } else if !all.isEmpty, !model.review || model.lifted {
            SpokenWords(words: all, sure: sure.count, room: room, gone: model.lifted ? run.gone : [], places: places)
        } else if model.phase == .listening {
            if !model.countingDown { ListeningLine() }
        } else if model.phase == .idle, !model.hint.isEmpty {
            Text(model.hint)
                .font(.token(Tokens.Typography.headline))
                .foregroundStyle(Color.ink2)
                .transition(.opacity)
        }
    }

    // MARK: Typing

    private var typingBox: some View {
        band(y: top, bottom: max(126, footBottom + 60)) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Type your tasks")
                    .font(.token(Tokens.Typography.title2, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(model.hears
                     ? "In any order, as it comes. Each thing to do becomes a task on its day."
                     : "Listening isn’t available here, so type or paste. Each thing to do becomes a task on its day.")
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(Color.ink2)
                    .padding(.top, 4)
                TextField("Tomorrow morning call the bank. On Friday book the dentist…", text: $model.text, axis: .vertical)
                    .font(.callout)
                    .lineLimit(4...10)
                    .padding(14)
                    .frame(minHeight: 112, alignment: .topLeading)
                    .background(Color.surface2, in: RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                            .strokeBorder(typingFocused ? Color.line2 : .line, lineWidth: 1)
                    }
                    .focused($typingFocused)
                    .disabled(model.busy)
                    .padding(.top, 16)
                    .accessibilityLabel("What you need to do")
                    .accessibilityIdentifier("speak.field")
                    .onChange(of: model.text) { _, text in
                        if text.count > SpeakModel.textMax { model.text = String(text.prefix(SpeakModel.textMax)) }
                    }
                if let problem = model.problem, !model.busy {
                    Text(problem.message)
                        .font(.token(Tokens.Typography.body))
                        .foregroundStyle(Color.ink2)
                        .padding(.top, 12)
                }
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: The tasks

    /// The tasks, right under the sky (or where the typing was): each can be reworded, moved, or left out. As wide as
    /// the screen, so the words flying in from where they were said have room.
    private var rows: some View {
        let items = model.drafts.items
        return band(y: model.typing ? top : (top + sky * 0.62).rounded(), bottom: max(134, footBottom + 68)) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(items) { draft in
                            DraftRow(model: model, draft: draft, today: today, style: .card,
                                     entrance: entrance(draft.id), places: places)
                                .id(draft.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .frame(maxWidth: 584)
                    .frame(maxWidth: .infinity)
                    if let problem = model.problem, !model.busy {
                        under(problem.message, font: .token(Tokens.Typography.body), color: .ink2, top: 16)
                    } else if model.out, !model.busy, model.count > 0 {
                        // why there's no speaking more: said once, quietly, under the tasks
                        under(VoiceCopy.limit, font: .token(Tokens.Typography.footnote), color: .ink3, top: 12)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: run.id) {
                    // the new rows in sight, as many as fit (the ones from before go up out of the way)
                    if let first = run.first { proxy.scrollTo(first, anchor: .top) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks to add")
    }

    private func under(_ text: String, font: Font, color: Color, top: CGFloat) -> some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .frame(maxWidth: 544, alignment: .leading)
            .padding(.top, top)
            .frame(maxWidth: .infinity)
    }

    /// Whether a row is in sight yet, and how it comes: while new tasks wait to land, none is (their words are about to
    /// fly; typed, the rows from before stay); then each as the landing says.
    private func entrance(_ id: UUID) -> RowEntrance {
        if pending, !model.typing || !landed.contains(id) { return RowEntrance(shown: false, kind: .plain) }
        guard let kind = run.rows[id] else { return RowEntrance() }
        return RowEntrance(shown: run.shown, kind: kind)
    }

    /// New tasks have come and are about to land.
    private var pending: Bool {
        !reduceMotion && !model.fresh.subtracting(landed).isEmpty
    }

    /// New tasks: once their rows are laid out (that's where the words fly to), they land.
    private func arrive(_ fresh: Set<UUID>) {
        let new = fresh.subtracting(landed)
        guard !new.isEmpty else { return }
        if reduceMotion {
            landed.formUnion(new)
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            land(new)
        }
    }

    /// The words said become the tasks: each title flies from its words (which leave at once) and each day from the
    /// word that named it, and the cards settle in around them, with the rows from before as they do. Typed, the new
    /// rows come into focus one by one.
    private func land(_ new: Set<UUID>) {
        let items = model.drafts.items
        let arriving = items.filter { new.contains($0.id) }
        landed.formUnion(new)
        guard !arriving.isEmpty else { return }
        var next = LandingRun()
        next.id = run.id + 1
        next.first = arriving.first?.id
        next.started = .now
        // the rows take their places unseen first, then come in, each part at its moment
        next.shown = false
        defer { show(next.id) }
        if model.typing {
            for (i, draft) in arriving.enumerated() { next.rows[draft.id] = .typed(delay: 0.12 + Double(i) * 0.07) }
            run = next
            return
        }
        let spoken = Landing.words(model.said) + Landing.words(model.saying)
        let plan = Landing.plan(spoken: spoken, tasks: arriving.map { (title: $0.title, day: DraftDays.label($0.date, today: today)) })
        // a word clipped at the top of the words (said long ago) has no place to fly from
        let edge = wordsTop + 4
        let wordPlaces = places.words
        let place: (Int) -> CGRect? = { i in
            guard let rect = wordPlaces[i], rect.maxY > edge else { return nil }
            return rect
        }
        for draft in items where !new.contains(draft.id) { next.rows[draft.id] = .before }
        for (i, draft) in arriving.enumerated() {
            let source = plan[i]
            let delay = Double(i) * Landing.stagger
            let settle = Landing.settle(i)
            var titleAt: Double?
            var dayAt: Double?
            if let title = source.title, let from = place(title.from) {
                next.gone.formUnion(title.words)
                let parts = Landing.split(draft.title, at: title.at)
                let flight = Flight(draft: draft.id, kind: .title, from: from, text: parts.rest, before: parts.before,
                                    delay: delay, settle: settle)
                next.flights.append(flight)
                titleAt = flight.end
            }
            // the day says it another way ("Fri, Oct 23" for "Friday"): it comes out of the word as the word fades
            if let day = source.day, let from = place(day) {
                let flight = Flight(draft: draft.id, kind: .day, from: from, text: DraftDays.label(draft.date, today: today),
                                    before: "", delay: delay + 0.05, settle: settle)
                next.flights.append(flight)
                dayAt = flight.end
            }
            next.rows[draft.id] = .land(settle: settle, title: titleAt, day: dayAt)
        }
        run = next
        // once everything has flown, the flights are put away
        let id = next.id
        let ends = next.flights.map(\.end).max() ?? 0
        Task {
            try? await Task.sleep(for: .seconds(ends + 0.1))
            if run.id == id { run.flights = [] }
        }
    }

    /// A frame after the rows of run `id` took their places unseen, they come in.
    private func show(_ id: Int) {
        Task {
            try? await Task.sleep(for: .milliseconds(16))
            if run.id == id { run.shown = true }
        }
    }

    // MARK: The foot

    /// The foot: one thing at a time, as round buttons in the middle (or the line saying what it is doing), each
    /// coming once what it follows is there.
    private func foot(_ step: Step) -> some View {
        band(y: height - footBottom - 44, bottom: footBottom) {
            HStack(spacing: 10) {
                buttons(step)
            }
            .frame(height: 44)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .id(step)
            .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.4).delay(reduceMotion ? 0 : footDelay(step))),
                                    removal: .identity))
        }
    }

    /// How long a step's buttons wait to come in: Done once listening has begun, Add once the tasks have landed.
    private func footDelay(_ step: Step) -> Double {
        switch step {
        case .listen: return 0.45
        case .work: return 0.22
        case .act: return !model.fresh.isEmpty && !model.typing ? 1.1 : 0.2
        case .ask, .type, .rest, .idle: return 0
        }
    }

    @ViewBuilder
    private func buttons(_ step: Step) -> some View {
        let n = model.count
        let retry = model.problem?.audio != nil || model.problem?.again != nil
        let settings = model.problem?.settings ?? false
        switch step {
        case .ask:
            Text(n == 1 ? "Leave without adding this task?" : "Leave without adding these \(n) tasks?")
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(Color.ink)
                .lineLimit(2)
                .padding(.trailing, 8)
            VoiceButton("Keep", variant: .secondary, pill: true) { model.confirming = false }
                .accessibilityFocused($focus, equals: .keep)
                .accessibilityIdentifier("speak.keep")
            VoiceButton("Leave", variant: .dangerQuiet, pill: true, action: model.close)
                .accessibilityIdentifier("speak.leave")
        case .listen:
            cancel
            VoiceButton("Done", variant: .primary, pill: true, action: model.stop)
                .keyboardShortcut(.return, modifiers: [])
                .accessibilityLabel("Done speaking")
                .accessibilityFocused($focus, equals: .done)
                .accessibilityIdentifier("speak.done")
        case .work:
            Text(model.doing)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(Color.ink3)
            if waited {
                cancel.transition(.opacity.animation(.easeOut(duration: Tokens.Motion.base)))
            }
        case .act:
            cancel
            if model.problem?.again != nil {
                VoiceButton("Try again", variant: .secondary, pill: true, action: model.retry)
                    .accessibilityFocused($focus, equals: .retry)
                    .accessibilityIdentifier("speak.retry")
            } else {
                VoiceButton(variant: .secondary, pill: true, action: model.more) {
                    SkyLabel(model.typing ? "Type more" : n > 0 ? "Speak more" : "Speak again", mark: !model.typing)
                }
                .disabled(model.out)
                .accessibilityFocused($focus, equals: .more)
                .accessibilityIdentifier("speak.more")
            }
            VoiceButton(n > 0 ? "Add \(VoiceCopy.tasks(n))" : "Add tasks", variant: .primary, pill: true, action: add)
                .disabled(n == 0)
                .keyboardShortcut(.return, modifiers: [])
                .accessibilityFocused($focus, equals: .add)
                .accessibilityIdentifier("speak.add")
        case .type:
            cancel
            if n > 0 { review(primary: false) }
            VoiceButton("Sort into tasks", variant: .primary, pill: true) { Task { await model.sort(model.text) } }
                .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("speak.sort")
        case .rest:
            // speaking is over for today: a task written by hand is the way on (the tasks already sorted come first)
            cancel
            if n > 0 {
                review(primary: true)
            } else {
                VoiceButton(variant: .primary, pill: true, action: writeInstead) {
                    HStack(spacing: 8) {
                        Image(systemName: Icon.plus).font(.system(size: 13, weight: .medium))
                        Text("New task")
                    }
                }
                .accessibilityFocused($focus, equals: .newTask)
                .accessibilityIdentifier("speak.newTask")
            }
        case .idle:
            cancel
            if n > 0 { review(primary: false) }
            VoiceButton(variant: retry || settings ? .secondary : .primary, pill: true, action: model.listen) {
                SkyLabel("Speak again")
            }
            .disabled(model.out || model.starting)
            .accessibilityFocused($focus, equals: .again)
            .accessibilityIdentifier("speak.again")
            if settings {
                VoiceButton("Open Settings", variant: .primary, pill: true, action: openSettings)
                    .accessibilityFocused($focus, equals: .retry)
                    .accessibilityIdentifier("speak.settings")
            } else if retry {
                VoiceButton("Try again", variant: .primary, pill: true, action: model.retry)
                    .accessibilityFocused($focus, equals: .retry)
                    .accessibilityIdentifier("speak.retry")
            }
        }
    }

    /// One step back: the question goes away; listening, writing down or finding the tasks stops (back to the tasks,
    /// if there are any); at the tasks, the screen closes, after asking.
    private var cancel: some View {
        VoiceButton("Cancel", variant: .secondary, pill: true, action: model.back)
            .accessibilityFocused($focus, equals: .cancel)
            .accessibilityIdentifier("speak.cancel")
    }

    private func review(primary: Bool) -> some View {
        VoiceButton("Review \(VoiceCopy.tasks(model.count))", variant: primary ? .primary : .secondary, pill: true) {
            model.review = true
        }
        .accessibilityFocused($focus, equals: .review)
        .accessibilityIdentifier("speak.review")
    }

    /// Typing instead of speaking, in the corner (typing is sorted by the AI too: with today's tokens used up there's
    /// nothing to switch to).
    @ViewBuilder
    private var typeInstead: some View {
        if model.hears, !(model.out && !model.typing) {
            VoiceButton(model.typing ? "Speak instead" : "Type instead", variant: .plain, size: .md) { model.type(!model.typing) }
                .tapTarget()
                .disabled(model.busy || model.hearing)
                .accessibilityIdentifier("speak.type")
                .padding(.top, max(16, insets.top + 8))
                .padding(.trailing, 16 + insets.trailing)
                .frame(width: window.width, alignment: .trailing)
        }
    }

    /// Esc steps back from wherever the screen is (the buttons come and go with the steps).
    private var escape: some View {
        Button("Back", action: model.back)
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
    }

    /// The focus goes to the step's next button once it is in sight (only while VoiceOver is on): Done as listening
    /// starts, Add as the tasks come, Keep when it asks, and back to Cancel, which asked, after Keep.
    private func follow(_ step: Step, from before: Step?) {
        let n = model.count
        let retry = model.problem?.audio != nil || model.problem?.again != nil || (model.problem?.settings ?? false)
        let next: Focus?
        switch step {
        case .ask: next = .keep
        case .listen: next = .done
        case .work, .type: next = nil
        case .act where before == .ask: next = .cancel
        case .act: next = n > 0 ? Focus.add : model.problem?.again != nil ? Focus.retry : Focus.more
        case .rest: next = n > 0 ? Focus.review : Focus.newTask
        case .idle: next = retry ? Focus.retry : Focus.again
        }
        guard let target = next, UIAccessibility.isVoiceOverRunning else { return }
        // (the buttons fade in after what they follow: Add once the tasks have landed)
        let wait = reduceMotion || before == .ask ? 0.15 : footDelay(step) + 0.15
        Task {
            try? await Task.sleep(for: .seconds(wait))
            focus = target
        }
    }
}

/// "Listening…", once listening has run a moment with nothing said yet.
private struct ListeningLine: View {
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 22
    @State private var shown = false

    var body: some View {
        Text("Listening…")
            .font(.system(size: size))
            .tracking(-0.011 * size)
            .foregroundStyle(Color.ink3)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.5).delay(0.55)) { shown = true }
            }
    }
}

// MARK: - Landing

/// The words said becoming the tasks, as it plays: how each row comes, what flies from where, which words have gone.
struct LandingRun {
    var id = 0
    var started = Date.distantPast
    /// The rows have taken their places and come in (a frame after the run starts, so each part's fade has a start).
    var shown = true
    /// The first new row: it is scrolled into sight.
    var first: UUID?
    var rows: [UUID: RowEntrance.Kind] = [:]
    var flights: [Flight] = []
    /// The words that flew (hidden where they were said).
    var gone: Set<Int> = []
}

/// A title, or a day, on its way from the word it was said as to its row.
struct Flight: Identifiable {
    enum Kind { case title, day }

    let draft: UUID
    let kind: Kind
    /// Where the word was said (in the screen's space).
    let from: CGRect
    /// What flies: the title from its first word said, or the day's label.
    let text: String
    /// The title's words before those said: they show where they are as the row settles.
    let before: String
    let delay: Double
    let settle: Double

    var id: String { "\(draft)-\(kind)" }

    /// When it has landed and the row's own field takes over.
    var end: Double {
        switch kind {
        case .title: return max(delay + Landing.flight, settle + 0.35)
        case .day: return delay + Landing.flight
        }
    }
}

/// The flights, drawn over everything while they last, a frame at a time.
private struct LandingFlights: View {
    let run: LandingRun
    let places: LandingPlaces
    let wordSize: CGFloat

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(run.started)
            ZStack(alignment: .topLeading) {
                ForEach(run.flights) { flight in
                    // (a moment past its end, so the row's own words are there when it goes)
                    if t < flight.end + 0.05, let to = target(flight) {
                        FlightView(flight: flight, to: to, t: t, wordSize: wordSize)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func target(_ flight: Flight) -> CGRect? {
        switch flight.kind {
        case .title: return places.titles[flight.draft]
        case .day: return places.days[flight.draft]
        }
    }
}

/// One flight at `t` seconds: it starts where the word was said, at the word's size, and lands on its row.
private struct FlightView: View {
    let flight: Flight
    let to: CGRect
    let t: Double
    let wordSize: CGFloat

    var body: some View {
        let e = CGFloat(Landing.ease(SkyMath.clamp((t - flight.delay) / Landing.flight, 0, 1)))
        switch flight.kind {
        case .title: title(e)
        case .day: day(e)
        }
    }

    /// The title, from its first word said: that word starts where it was said, on its line, at its size.
    private func title(_ e: CGFloat) -> some View {
        let font = UIFont.preferredFont(forTextStyle: .callout)
        let scale = wordSize / font.pointSize
        let x0 = flight.before.isEmpty ? 0 : (flight.before as NSString).size(withAttributes: [.font: font]).width
        let y0 = font.lineHeight / 2
        let dx = flight.from.minX - to.minX - x0 * scale
        let dy = flight.from.midY - to.minY - y0 * scale
        let settled = SkyMath.clamp((t - flight.settle) / 0.35, 0, 1)
        return ZStack(alignment: .topLeading) {
            if !flight.before.isEmpty {
                // the words before the ones said show where they are as the row settles
                (Text(flight.before).foregroundStyle(Color.ink) + Text(flight.text).foregroundStyle(Color.clear))
                    .font(.callout)
                    .frame(width: to.width, alignment: .topLeading)
                    .offset(x: to.minX, y: to.minY)
                    .opacity(settled)
            }
            (Text(flight.before).foregroundStyle(Color.clear) + Text(flight.text).foregroundStyle(Color.ink))
                .font(.callout)
                .frame(width: to.width, alignment: .topLeading)
                .scaleEffect(scale + (1 - scale) * e, anchor: .topLeading)
                .offset(x: to.minX + dx * (1 - e), y: to.minY + dy * (1 - e))
        }
    }

    /// The day, from the word that named it: as large as the word, or as fits on it when it says it another way.
    private func day(_ e: CGFloat) -> some View {
        let size = UIFont.preferredFont(forTextStyle: .footnote).pointSize
        let scale = min(wordSize / size, flight.from.width / max(1, to.width))
        let dx = flight.from.minX - to.minX
        let dy = flight.from.midY - to.midY
        return Text(flight.text)
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(Color.ink2)
            .lineLimit(1)
            .fixedSize()
            .frame(width: to.width, height: to.height, alignment: .leading)
            .scaleEffect(scale + (1 - scale) * e, anchor: .leading)
            .offset(x: to.minX + dx * (1 - e), y: to.minY + dy * (1 - e))
            .opacity(SkyMath.clamp((t - flight.delay) / 0.3, 0, 1))
    }
}
