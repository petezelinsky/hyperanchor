import SwiftUI
import UIKit

/// The periods' AI summaries as the server keeps them (`known` in AiSummary.tsx), for as long as the app runs: coming
/// back to a period shows its summary at once, and the periods being written are known wherever the page goes.
@MainActor
@Observable
final class SummaryBook {
    static let shared = SummaryBook()

    /// Each period's state, by `key(account:period:start:)`.
    private(set) var states: [String: SummaryState] = [:]
    /// Periods whose summary is being written now (it carries on if the page is left meanwhile).
    private(set) var writing: Set<String> = []

    init() {
        // Summaries used to be kept on this device; they live on the server now, so the old copies go.
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("summary:") {
            defaults.removeObject(forKey: key)
        }
    }

    static func key(account: String, period: Stats.Period, start: DayKey) -> String {
        "\(account):\(period.rawValue):\(start)"
    }

    /// Asks the server for one period's state; false when it couldn't say.
    @discardableResult
    func load(_ backend: Backend, account: String, period: Stats.Period, start: DayKey) async -> Bool {
        guard let p = SummaryInput.Period(rawValue: period.rawValue),
              let state = try? await backend.summaryState(period: p, start: start) else { return false }
        states[Self.key(account: account, period: period, start: start)] = state
        return true
    }

    /// Asks for several periods at once (today's week, month and year, and the period before the one shown), so
    /// switching or stepping back finds each summary already there.
    func preload(_ backend: Backend, account: String, periods: [(Stats.Period, DayKey)]) async {
        let missing = periods.filter { states[Self.key(account: account, period: $0.0, start: $0.1)] == nil }
        guard !missing.isEmpty,
              let answer = try? await backend.summaryStates(missing.map { "\($0.0.rawValue):\($0.1)" }) else { return }
        for (period, start) in missing {
            let key = Self.key(account: account, period: period, start: start)
            if states[key] == nil, let state = answer["\(period.rawValue):\(start)"] { states[key] = state }
        }
    }

    /// Signed out, or the account deleted: nothing of anyone's summaries stays in memory.
    func reset() {
        states = [:]
        writing = []
    }

    func keep(_ state: SummaryState, for key: String) { states[key] = state }
    func began(_ key: String) { writing.insert(key) }
    func ended(_ key: String) { writing.remove(key) }

    /// A summary deleted from the history: its period shows none, and its next one still waits for its turn (the count
    /// it was written at stays); every period of the account counts one summary fewer.
    func forget(_ id: String, account: String) {
        for (key, state) in states where key.hasPrefix("\(account):") {
            states[key] = SummaryState(current: state.current?.id == id ? nil : state.current, since: state.since,
                                       total: max(0, state.total - 1))
        }
    }
}

extension AIFailure {
    /// What the summary says when it couldn't be written (`PROBLEMS` in AiSummary.tsx).
    var summaryProblem: String {
        switch self {
        case .limit: "That’s all of today’s AI tokens. More tomorrow."
        case .notConfigured: "The summary isn’t set up on this server yet."
        case .refused: "This one couldn’t be summarized."
        case .busy: "Claude is busy right now. Try again in a moment."
        case .offline: "You’re offline. Try again when you’re back."
        case .failed, .tooLong: "The summary didn’t come through. Try again."
        }
    }
}

/// The AI summary, first on Analytics (AiSummary.tsx): one slim row — what it is, a line under it, and Summarize — until
/// it is written; then a few plain lines on how the period went, written by Claude from the page's own numbers and task
/// titles, and kept on the server so they read the same anywhere.
///
/// A period's summary waits for 8 tasks done in a week (32 in a month, 128 in a year), and after each one for as many
/// more again; until then the button is dimmed, the line says how many are still to go, and a tap on the button says
/// why (as does the iPad's pointer over it). The summary can be hidden (one choice for every period, kept on this
/// device); once there are two, History lists them all. The press on Summarize sends a ring of liquid glass over the
/// page while the card opens on the shape of a few lines, which become the summary as it comes into focus.
struct SummaryRow: View {
    let period: Stats.Period
    let start: DayKey
    let current: Bool
    /// The period's tasks done, as the page counts them (the server counts them again).
    let done: Int
    let account: String
    let lens: LensDriver
    /// A short window (the iPad on its side): a little less air, as on the web.
    var tight = false
    /// What the server writes the summary from, worked out when it's asked for.
    let input: () -> SummaryInput

    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(\.analyticsWidth) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The summary folded away to its row, for every period.
    @AppStorage("summaryHidden") private var hidden = false
    @State private var problem: String?
    /// The summary just written here: it comes into focus part by part.
    @State private var fresh: String?
    @State private var history = false
    /// Summarize pressed before the person allowed the AI: the question comes first.
    @State private var askingAI = false

    private let offer = AIOffer.shared

    private var key: String { SummaryBook.key(account: account, period: period, start: start) }
    private var unlock: SummaryInput.Period { SummaryInput.Period(rawValue: period.rawValue) ?? .week }
    private var phone: Bool { room <= Fold.phone }
    private var fold: Animation { Motion.choose(Motion.out(0.46), reduceMotion: reduceMotion) }

    /// What the card shows under its row: nothing, the shape of a few lines while Claude reads, or the summary.
    private enum Shown: Equatable {
        case none, skeleton
        case summary(SavedSummary)

        var id: String {
            switch self {
            case .none: "none"
            case .skeleton: "skeleton"
            case .summary(let s): s.id
            }
        }
    }

    var body: some View {
        let book = SummaryBook.shared
        let state = book.states[key]
        let writing = book.writing.contains(key)
        let saved = state?.current
        let remaining = state.map { unlock.toUnlock(done: done, since: $0.since) } ?? 0
        let why = AnalyticsWords.summaryWhy(period, current: current, state: state, remaining: remaining, left: offer.left)
        let can = state != nil && !writing && why == nil
        let shown: Shown = writing ? .skeleton : saved.map { hidden ? .none : .summary($0) } ?? .none
        let line = AnalyticsWords.summaryLine(period, current: current, state: state, writing: writing, remaining: remaining,
                                              hidden: hidden, today: clock.today)

        VStack(alignment: .leading, spacing: 0) {
            row(line: line, writing: writing) {
                actions(state: state, saved: saved, writing: writing, can: can, why: why)
            }
            if let problem, !writing {
                Text(problem)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, phone ? 16 : 62)
                    .padding(.trailing, phone ? 16 : 22)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .hairline(.top)
                    .transition(.opacity)
            }
            switch shown {
            case .none:
                EmptyView()
            case .skeleton:
                // The shape of a few lines, while Claude reads.
                GeometryReader { geo in
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array([0.92, 0.84, 0.58].enumerated()), id: \.offset) { i, share in
                            Skeleton(delay: Double(i) * 0.12)
                                .frame(width: geo.size.width * share, height: 13)
                        }
                    }
                }
                .frame(height: 13 * 3 + 9 * 2)
                .padding(.leading, phone ? 16 : 62)
                .padding(.trailing, phone ? 16 : 22)
                .padding(.top, 4)
                .padding(.bottom, 20)
                .transition(.opacity)
            case .summary(let s):
                Told(saved: s, fresh: fresh == s.id)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .analyticsCard()
        .animation(fold, value: shown.id)
        .accessibilityElement(children: .contain)
        .task(id: key) {
            problem = nil
            fresh = nil
            await SummaryBook.shared.load(model.session.backend, account: account, period: period, start: start)
        }
        .sheet(isPresented: $history) {
            SummaryHistory(today: clock.today) { id in
                SummaryBook.shared.forget(id, account: account)
            }
        }
        // Allowed: the summary is written, as if pressed again.
        .aiQuestion(isPresented: $askingAI) {
            if !reduceMotion { lens.tap() }
            write(had: SummaryBook.shared.states[key])
        }
    }

    // MARK: The row

    /// The spark, "AI summary" and its line, then the buttons; on a phone the buttons go under the words.
    @ViewBuilder
    private func row<Actions: View>(line: String, writing: Bool, @ViewBuilder actions: () -> Actions) -> some View {
        let words = VStack(alignment: .leading, spacing: 0) {
            Text("AI summary")
                .type(Tokens.Typography.body, weight: .semibold)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(line)
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Group {
            if room <= Fold.slim {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Spark(writing: writing)
                        words
                    }
                    actions()
                        .padding(.leading, 44)
                }
            } else {
                HStack(spacing: phone ? 12 : 14) {
                    Spark(writing: writing)
                    words
                    actions()
                }
            }
        }
        .padding(.leading, phone ? 14 : 16)
        .padding(.trailing, phone ? 12 : 14)
        .padding(.vertical, phone ? 12 : tight ? 10 : 13)
    }

    /// History (once there are two summaries), Hide or Show (once written), and the button that writes one: shown until
    /// the summary is written, then again once another one can be asked for.
    private func actions(state: SummaryState?, saved: SavedSummary?, writing: Bool, can: Bool, why: String?) -> some View {
        let history = (state?.total ?? 0) >= 2
        let toggle = saved != nil && !writing
        let button = writing || saved == nil || can
        return HStack(spacing: 2) {
            if history {
                QuietButton(title: "History", symbol: "clock.arrow.circlepath") { self.history = true }
                    .help("Every summary written")
                    .accessibilityHint("Every summary written")
            }
            if toggle {
                QuietButton(title: hidden ? "Show" : "Hide", symbol: "chevron.down", turned: !hidden) {
                    withAnimation(fold) { hidden.toggle() }
                }
            }
            if button {
                Button {
                    press(can: can, why: why, state: state, writing: writing)
                } label: {
                    HStack(spacing: 7) {
                        if writing {
                            TurningRing()
                        } else {
                            SparkGlyph()
                                .stroke(.foreground, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
                                .frame(width: 15, height: 15)
                                .accessibilityHidden(true)
                        }
                        Text(writing ? "Writing…" : saved != nil ? "Write again" : "Summarize")
                            .lineLimit(1)
                    }
                }
                .buttonStyle(SummaryButtonStyle(off: !can && !writing))
                .fixedSize()
                .pressesLens(lens, enabled: can && AIConsent.shared.granted)
                // The pointer over it says why it's off, or what it costs.
                .help(why ?? (can ? AnalyticsWords.summaryPrice(left: offer.left) : ""))
                .accessibilityHint(why.map { $0 + "." } ?? "")
                .padding(.leading, history || toggle || room > Fold.slim ? 6 : 0)
            }
        }
        .fixedSize()
    }

    // MARK: Writing

    private func press(can: Bool, why: String?, state: SummaryState?, writing: Bool) {
        guard can else {
            if let why {
                // Off: the tap says why, under the row.
                let said = why + "."
                withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { problem = said }
                UIAccessibility.post(notification: .announcement, argument: said)
            } else if state == nil, !writing {
                // The server hasn't said yet whether the period is ready (offline, say): ask again.
                let backend = model.session.backend
                Task {
                    if await !SummaryBook.shared.load(backend, account: account, period: period, start: start) {
                        let said = AIFailure.offline.summaryProblem
                        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { problem = said }
                        UIAccessibility.post(notification: .announcement, argument: said)
                    }
                }
            }
            return
        }
        // Not allowed yet: the AI question first, and Allow writes it.
        guard AIConsent.shared.granted else {
            askingAI = true
            return
        }
        // The ring goes out from where the button was pressed; without a finger (VoiceOver, a keyboard), a light one
        // from its middle.
        if !reduceMotion {
            if lens.holding { lens.release() } else { lens.tap() }
        }
        write(had: state)
    }

    private func write(had: SummaryState?) {
        let book = SummaryBook.shared
        let key = self.key
        guard !book.writing.contains(key) else { return }
        let input = self.input()
        let backend = model.session.backend
        let period = self.period
        let current = self.current
        let fold = self.fold
        let show = { (text: String) in
            withAnimation(fold) { problem = text }
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        withAnimation(fold) {
            problem = nil
            fresh = nil
            book.began(key)
        }
        Task {
            do {
                let answer = try await backend.summarize(input)
                guard let saved = answer.saved else { throw AIFailure.failed }
                withAnimation(fold) {
                    book.keep(SummaryState(current: saved, since: saved.done, total: (book.states[key]?.total ?? had?.total ?? 0) + 1), for: key)
                    book.ended(key)
                    fresh = saved.id
                    // A new summary shows, even where they were hidden.
                    hidden = false
                }
                offer.left(answer.left)
                UIAccessibility.post(notification: .announcement, argument: answer.summary.headline)
                return
            } catch let locked as SummaryLocked {
                // The server counts the period's tasks itself: its numbers stand.
                show(AnalyticsWords.summaryLocked(period, current: current, written: had?.current != nil, need: locked.need, done: locked.done))
            } catch let failure as AIFailure {
                show(failure.summaryProblem)
                if failure == .limit { offer.left(0) }
            } catch APIError.unauthorized {
                store.onUnauthorized?()
            } catch {
                show(AIFailure.failed.summaryProblem)
            }
            withAnimation(fold) { book.ended(key) }
        }
    }
}

/// The spark in its soft square; while Claude reads, it breathes (still with Reduce Motion).
private struct Spark: View {
    let writing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if writing && !reduceMotion {
                glyph.phaseAnimator([false, true]) { view, inhaled in
                    view.scaleEffect(inhaled ? 0.92 : 1).opacity(inhaled ? 0.7 : 1)
                } animation: { _ in
                    .easeInOut(duration: 0.8)
                }
            } else {
                glyph
            }
        }
        .frame(width: 32, height: 32)
        .background(.surface3, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        SparkGlyph()
            .stroke(.ink2, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
            .frame(width: 15, height: 15)
    }
}

/// What Claude wrote, across the card under its name: the gist (in bold) and what it saw, as one paragraph; then the
/// one thing to try. Freshly written, each part comes into focus in turn, out of a soft blur, settling up into place
/// (with Reduce Motion it fades in).
private struct Told: View {
    let saved: SavedSummary
    let fresh: Bool
    @Environment(\.analyticsWidth) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The lines' longest measure (`76ch` on the web).
    @ScaledMetric(relativeTo: .callout) private var measure: CGFloat = 630
    @State private var arrived = false

    /// When each part starts coming into focus, in seconds: the headline, each point, then the next step.
    private var delays: [Double] {
        let n = saved.summary.points.count
        return [0] + (0..<n).map { 0.14 + Double($0) * 0.09 } + [0.2 + Double(n) * 0.09]
    }

    private var arriving: Bool { fresh && !reduceMotion }
    /// How long one part takes to come into focus.
    private static let focus: Double = 0.62
    /// How long the whole summary takes to arrive: the last part's delay, and its own focus.
    private var arrival: Double { (delays.last ?? 0) + Self.focus }

    var body: some View {
        let s = saved.summary
        VStack(alignment: .leading, spacing: 8) {
            paragraph
                .type(Tokens.Typography.callout)
                .lineSpacing(2)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: measure, alignment: .leading)
            if !s.next.isEmpty {
                (Text(AnalyticsWords.next(saved.period)).fontWeight(.semibold).foregroundStyle(.ink) + Text(" " + s.next))
                    .type(Tokens.Typography.body)
                    .lineSpacing(2)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: measure, alignment: .leading)
                    .modifier(InFocus(progress: arriving && !arrived ? 0 : 1, delay: delays.last ?? 0, total: arrival, plain: !arriving))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .padding(.leading, room <= Fold.phone ? 16 : 62)
        .padding(.trailing, room <= Fold.phone ? 16 : 22)
        .padding(.bottom, 18)
        .padding(.top, -3)
        .opacity(fresh && reduceMotion && !arrived ? 0 : 1)
        .onAppear {
            guard fresh, !arrived else { return }
            if reduceMotion {
                withAnimation(Motion.reduced) { arrived = true }
            } else {
                withAnimation(.linear(duration: arrival)) { arrived = true }
            }
        }
    }

    /// The headline and the points, one paragraph. From iOS 18 each part comes into focus on its own; before, the
    /// paragraph comes as one.
    @ViewBuilder
    private var paragraph: some View {
        let s = saved.summary
        if #available(iOS 18.0, *) {
            s.points.enumerated().reduce(Text(s.headline).fontWeight(.semibold).customAttribute(SummaryPart(index: 0))) { text, point in
                text + Text(" " + point.element).customAttribute(SummaryPart(index: point.offset + 1))
            }
            .textRenderer(PartsInFocus(elapsed: arriving && !arrived ? 0 : arrival, delays: delays, focus: Self.focus))
        } else {
            s.points.reduce(Text(s.headline).fontWeight(.semibold)) { $0 + Text(" " + $1) }
                .modifier(InFocus(progress: arriving && !arrived ? 0 : 1, delay: 0, total: arrival, plain: !arriving))
        }
    }
}

/// A part of a summary's paragraph (its headline, or one of its points), for the renderer that brings each into focus.
@available(iOS 18.0, *)
private struct SummaryPart: TextAttribute {
    let index: Int
}

/// Draws a paragraph's parts coming into focus in turn: each, from its delay, out of an 8-point blur and 8 points
/// lower, over `focus` seconds, easing out (the web's `summary-in`).
@available(iOS 18.0, *)
private struct PartsInFocus: TextRenderer {
    /// Seconds since the paragraph arrived.
    var elapsed: Double
    let delays: [Double]
    let focus: Double

    var animatableData: Double {
        get { elapsed }
        set { elapsed = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                let part = run[SummaryPart.self]?.index ?? 0
                let delay = delays.indices.contains(part) ? delays[part] : 0
                let p = focusEase((elapsed - delay) / focus)
                var ctx = context
                if p < 1 {
                    ctx.opacity = p
                    ctx.addFilter(.blur(radius: 8 * (1 - p)))
                    ctx.translateBy(x: 0, y: 8 * (1 - p))
                }
                ctx.draw(run)
            }
        }
    }
}

/// `ease-out` (0.2, 0.8, 0.2, 1) at `t`, held to 0…1: how far a part has come into focus.
private func focusEase(_ t: Double) -> Double {
    UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
        .value(at: min(1, max(0, t)))
}

/// A whole view coming into focus as the summary arrives: `progress` runs from 0 to 1 over the arrival (`total`
/// seconds), and this view comes from `delay` on, out of an 8-point blur and 8 points lower, over 0.62 seconds, easing
/// out. `plain`: shown as it is.
private struct InFocus: ViewModifier, Animatable {
    var progress: Double
    let delay: Double
    let total: Double
    let plain: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = plain ? 1 : focusEase((progress * total - delay) / 0.62)
        content
            .opacity(p)
            .blur(radius: 8 * (1 - p))
            .offset(y: 8 * (1 - p))
    }
}

/// The quiet buttons beside the summary's button (History, Hide, Show): gray words, a soft gray under the finger or
/// the pointer; 30 points tall, with taps that reach 44.
private struct QuietButton: View {
    let title: String
    let symbol: String
    /// The chevron turned over (the summary shown: Hide).
    var turned = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if symbol == "chevron.down" {
                    Text(title)
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(turned ? 180 : 0))
                        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: turned)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .medium))
                        .accessibilityHidden(true)
                    Text(title)
                }
            }
        }
        .buttonStyle(QuietStyle(hovering: hovering))
        .onHover { hovering = $0 }
    }
}

private struct QuietStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let lit = hovering || configuration.isPressed
        configuration.label
            .type(Tokens.Typography.footnote, weight: .medium)
            .foregroundStyle(lit ? Color.ink : .ink3)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(lit ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .animation(.easeOut(duration: Tokens.Motion.fast), value: lit)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .padding(.vertical, -7)
    }
}

/// The summary's button: black (white in dark mode), 34 points tall, with taps that reach 44. Dimmed while the summary
/// waits (a tap then says why); "Writing…" stays at full strength.
private struct SummaryButtonStyle: ButtonStyle {
    let off: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(Tokens.Typography.footnote, weight: .medium)
            .foregroundStyle(Color.onPrimary)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(height: 34)
            .background(.primaryFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(off ? 0.4 : configuration.isPressed ? 0.86 : 1)
            .scaleEffect(configuration.isPressed && !off ? 0.98 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .padding(.vertical, -5)
    }
}

/// The small turning ring on the button while Claude writes (still with Reduce Motion).
private struct TurningRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
            ZStack {
                Circle().stroke(.foreground.opacity(0.3), lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: 0.25)
                    .stroke(.foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(reduceMotion ? 0 : turn * 360))
            }
        }
        .frame(width: 13, height: 13)
        .accessibilityHidden(true)
    }
}
