import SwiftUI
import UIKit

/// The AI summary's state for the whole app (AiSummary.tsx and TaskApp.tsx on the web): each period's summary as the
/// server keeps it, asked for once and kept while the app runs, so coming back to a period shows its summary at once;
/// the periods being written now (the writing goes on if the page is left); whether the summary is open; and what the
/// bar's button shows for the period on screen.
@MainActor
@Observable
final class SummaryStore {
    static let shared = SummaryStore()

    /// The period on screen: no summary yet, one written, or one being written.
    enum Mark: Sendable { case none, written, writing }

    /// Each period's state, by `key(account:period:start:)`.
    private(set) var known: [String: SummaryState] = [:]
    /// Periods whose summary is being written now.
    private(set) var writing: Set<String> = []
    /// The iPad's sidebar on the right or the iPhone's sheet is open. The iPad remembers it; the iPhone opens it only
    /// when asked.
    private(set) var open = false
    /// What the bar's button shows: the spark filled once the period on screen has a summary, breathing while Claude
    /// writes it.
    var mark: Mark = .none

    /// UI tests start clean every launch (`-uitest`): nothing is read from or written to disk then.
    @ObservationIgnored private let persists = !ProcessInfo.processInfo.arguments.contains("-uitest")
    @ObservationIgnored private let defaults = UserDefaults.standard
    private static let openKey = "summary.open"

    func key(account: String, period: SummaryPeriod, start: DayKey) -> String { "\(account):\(period.rawValue):\(start)" }

    /// The page appears: the iPad's sidebar is as it was left; the iPhone's sheet stays closed until asked for.
    func restore(regular: Bool) {
        open = regular && persists && defaults.bool(forKey: Self.openKey)
    }

    /// Opens or closes it (the button in the bar, the sidebar's own button, the sheet).
    func setOpen(_ value: Bool, regular: Bool) {
        open = value
        if regular && persists { defaults.set(value, forKey: Self.openKey) }
    }

    /// A period's summary as the server keeps it (what's known shows at once; the server's answer replaces it).
    func load(_ key: String, period: SummaryPeriod, start: DayKey, backend: Backend) async {
        guard let state = try? await backend.summaryState(period, start: start) else { return }
        known[key] = state
    }

    /// Several periods at once (the week, month and year around today, and the period before the one on screen), so
    /// switching between them finds each summary already there.
    func preload(account: String, _ periods: [(period: SummaryPeriod, start: DayKey)], backend: Backend) async {
        let missing = periods.filter { known[key(account: account, period: $0.period, start: $0.start)] == nil }
        guard !missing.isEmpty, let states = try? await backend.summaryStates(missing) else { return }
        for p in missing {
            let k = key(account: account, period: p.period, start: p.start)
            if known[k] == nil, let s = states[SummaryState.key(p.period, start: p.start)] { known[k] = s }
        }
    }

    /// How asking for a summary ended.
    enum Outcome: Sendable {
        case saved(SavedSummary)
        /// The server counts the period's tasks itself: `done` so far, `need` to unlock it.
        case locked(done: Int, need: Int)
        case failed(AIFailure)
        case signedOut
    }

    /// Asks Claude for the period's summary; the server keeps it and it becomes the period's own.
    func write(_ input: SummaryInput, key: String, backend: Backend) async -> Outcome {
        writing.insert(key)
        defer { writing.remove(key) }
        do {
            let answer = try await backend.summarize(input)
            AIOffer.shared.left(answer.left)
            guard let saved = answer.saved else { return .failed(.failed) }
            known[key] = SummaryState(current: saved, since: saved.done, total: (known[key]?.total ?? 0) + 1)
            return .saved(saved)
        } catch let locked as SummaryLocked {
            return .locked(done: locked.done, need: locked.need)
        } catch let failure as AIFailure {
            if failure == .limit { AIOffer.shared.left(0) }
            return .failed(failure)
        } catch APIError.unauthorized {
            return .signedOut
        } catch {
            return .failed(.failed)
        }
    }

    /// Deleted in the history: its period shows no summary, and its next one still waits (the count it was written at
    /// stays).
    func deleted(_ id: String) {
        for (k, s) in known {
            known[k] = SummaryState(current: s.current?.id == id ? nil : s.current, since: s.since, total: max(0, s.total - 1))
        }
    }

    /// Signed out: the next account has its own.
    func reset() {
        known = [:]
        mark = .none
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

// MARK: - Claude's spark

/// Claude's spark (`SparkIcon` on the web): four soft points, drawn on a 16-point grid. Stroked as an outline, or filled.
struct SparkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 16
        let o = CGPoint(x: rect.midX - 8 * s, y: rect.midY - 8 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        path.move(to: p(8, 2.25))
        path.addCurve(to: p(13.75, 8), control1: p(8.3, 6.3), control2: p(9.7, 7.7))
        path.addCurve(to: p(8, 13.75), control1: p(9.7, 8.3), control2: p(8.3, 9.7))
        path.addCurve(to: p(2.25, 8), control1: p(7.7, 9.7), control2: p(6.3, 8.3))
        path.addCurve(to: p(8, 2.25), control1: p(6.3, 7.7), control2: p(7.7, 6.3))
        path.closeSubpath()
        return path
    }
}

/// The spark as a sign: an outline, or filled once there is something to read. While Claude writes it breathes.
struct Spark: View {
    var size: CGFloat = 15
    var filled = false
    var breathing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        ZStack {
            if filled { SparkShape().fill(.foreground) }
            SparkShape().stroke(.foreground, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(breathing && phase ? 90 : 0))
        .scaleEffect(breathing && phase ? 0.78 : 1)
        .onChange(of: breathing, initial: true) { _, on in
            guard on, !reduceMotion else {
                phase = false
                return
            }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { phase = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The button in the bar

/// The button in the bar that opens the AI summary (`SummaryToggle`): a small square framed like the arrows beside the
/// title, in their colors, with Claude's spark: an outline until the period on screen has a summary, filled once it
/// does; while Claude writes, the spark breathes and a short arc runs round the frame. On the iPad it stands at the
/// right end of the bar and steps aside while the sidebar is open (the sidebar takes its corner); on the iPhone it is
/// at the right of the second row, in line with the arrows.
struct SummaryToggle: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let offer = AIOffer.shared
    private let summaries = SummaryStore.shared

    var body: some View {
        let regular = sizeClass == .regular
        if offer.summary ?? true, !(regular && summaries.open) {
            let mark = summaries.mark
            let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
            Button {
                summaries.setOpen(true, regular: regular)
            } label: {
                Spark(size: 15, filled: mark == .written, breathing: mark == .writing)
                    .foregroundStyle(mark == .none ? Color.ink2 : .ink)
                    .frame(width: 32, height: 32)
                    .background(.surface, in: shape)
                    .overlay(shape.strokeBorder(.line2, lineWidth: 1))
                    .overlay {
                        if mark == .writing && !reduceMotion { WritingArc(shape: shape) }
                    }
                    .tapArea()
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(mark == .written ? "AI summary: one is written for this period" : mark == .writing ? "AI summary: Claude is writing it" : "AI summary")
            .accessibilityShowsLargeContentViewer { Label("AI summary", systemImage: Icon.summary) }
            .accessibilityIdentifier("summary.toggle")
            .transition(.opacity)
        }
    }
}

/// A short arc of ink running round the button's frame while Claude writes: pale at its tail, ink at its head.
private struct WritingArc: View {
    let shape: RoundedRectangle
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: still)) { time in
            let turn = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8 * 360
            shape.strokeBorder(arc(turn), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    private func arc(_ turn: Double) -> AngularGradient {
        let stops: [Gradient.Stop] = [
            Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .clear, location: 0.53),
            Gradient.Stop(color: .ink4, location: 0.8), Gradient.Stop(color: .ink, location: 0.98),
            Gradient.Stop(color: .clear, location: 1),
        ]
        return AngularGradient(stops: stops, center: .center, angle: .degrees(turn))
    }
}

// MARK: - The summary

/// The AI summary (`AiSummary`): in a sidebar on the right of Analytics on the iPad, in a sheet on the iPhone. It says
/// which period it is about; then, once written, a few plain lines on how the period went, written by Claude from the
/// page's own numbers and task titles, within the day's token allowance, and kept on the server so it reads the same
/// anywhere: the gist, what stood out, and one thing to try next.
///
/// It waits for the period to have something in it: 8 tasks done for a week, 32 for a month, 128 for a year, and after
/// each summary as many more again before the next one. Until then a line fills towards it. Once there are two
/// summaries, they gather in a history where each can be read again or deleted. The press that asks for one sends a
/// ring of liquid glass over the page (LiquidLens.swift); the summary shows its shape while Claude reads, and comes in
/// line by line.
struct SummaryPanel: View {
    let input: SummaryInput
    /// Tasks done in the period: nil until its tasks have come (until then nothing is offered, nor said to be missing).
    let done: Int?
    /// The period's name on the page ("This week", "Last month", "Nov 9 – 15").
    let name: String
    /// Where this period's summary is kept (`SummaryStore.key`).
    let key: String
    /// The iPhone's sheet (a close button) rather than the iPad's sidebar (a button that hides it).
    let phone: Bool
    let lens: LensDriver
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var problem: String?
    /// The summary just written: its lines come in one after another.
    @State private var fresh: String?
    @State private var history = false
    private let offer = AIOffer.shared
    private let summaries = SummaryStore.shared

    /// About what a summary costs (the server sets this much aside, and counts what it really cost).
    private static let about = 3000

    private var period: SummaryPeriod { input.period }
    /// "this week" (the period running now), "that week" (one gone by), "today", "that day".
    private var when: String {
        period == .day ? (input.current ? "today" : "that day") : "\(input.current ? "this" : "that") \(period.rawValue)"
    }

    var body: some View {
        let state = summaries.known[key]
        let writing = summaries.writing.contains(key)
        let current = state?.current

        VStack(spacing: 0) {
            header(lit: current != nil, history: (state?.total ?? 0) >= 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name == input.label ? name : "\(name) · \(input.label)")
                        .type(Tokens.Typography.caption, weight: .medium)
                        .foregroundStyle(.ink3)
                        .padding(.bottom, 12)
                    Group {
                        if writing {
                            reading
                        } else if let current {
                            SummaryBody(summary: current, noun: current.period.rawValue, fresh: fresh == current.id)
                        } else {
                            intro(state: state)
                        }
                    }
                    .id(writing ? "writing" : current?.id ?? "intro")
                    .transition(.opacity)
                    footer(state: state, writing: writing)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, phone ? 20 : 28)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: writing)
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: current?.id)
        .onChange(of: key) {
            problem = nil
            fresh = nil
        }
        .sheet(isPresented: $history) {
            SummaryHistory()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.panel")
    }

    // MARK: The header: its name, the history, and the way out

    private func header(lit: Bool, history: Bool) -> some View {
        HStack(spacing: 10) {
            Spark(size: 16, filled: lit, breathing: summaries.writing.contains(key))
                .foregroundStyle(.ink)
                .frame(width: 20, height: 20)
            Text("AI summary")
                .type(Tokens.Typography.callout, weight: .semibold)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            if history {
                iconButton("clock.arrow.circlepath", "History", id: "summary.history") { self.history = true }
                    .accessibilityHint("Every summary written")
            }
            if phone {
                iconButton(Icon.close, "Close", id: "summary.close", action: close)
            } else {
                iconButton("sidebar.right", "Hide AI summary", id: "summary.close", action: close)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .frame(minHeight: 56)
        .hairline(.bottom)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func iconButton(_ symbol: String, _ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.ink3)
                .frame(width: 32, height: 32)
                .tapArea()
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
        .accessibilityIdentifier(id)
    }

    // MARK: Before it is written, and while Claude reads

    @ViewBuilder
    private func intro(state: SummaryState?) -> some View {
        let settled = state != nil && done != nil
        let remaining = settled ? period.toUnlock(done: done ?? 0, since: state?.since) : 0
        VStack(alignment: .leading, spacing: 0) {
            Text(input.current ? "How this \(period.rawValue) is going, in a few lines, written by Claude."
                 : period == .day ? "How this day went, in a few lines, written by Claude." : "How that \(period.rawValue) went, in a few lines, written by Claude.")
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if settled && remaining > 0 {
                let need = period.unlock
                let have = max(0, need - remaining)
                HStack(spacing: 12) {
                    GeometryReader { g in
                        Capsule().fill(.line2)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.ink).frame(width: g.size.width * CGFloat(have) / CGFloat(need))
                            }
                    }
                    .frame(height: 6)
                    Text("\(AnalyticsWords.num(have))/\(AnalyticsWords.num(need))")
                        .type(Tokens.Typography.footnote, weight: .semibold)
                        .foregroundStyle(.ink)
                        .monospacedDigit()
                }
                .padding(.top, 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(have) of \(need) tasks done")
                Text(state?.since != nil
                     ? AnalyticsWords.plural(remaining, "The next summary unlocks after {n} more task done \(when).", "The next summary unlocks after {n} more tasks done \(when).")
                     : "\(AnalyticsWords.plural(need, "Unlocks once {n} task is done", "Unlocks once {n} tasks are done")) \(when): \(AnalyticsWords.num(remaining)) to go.")
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
    }

    private var reading: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Claude is reading your \(period.rawValue)…")
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink2)
                .padding(.bottom, 14)
            SummarySkeleton()
        }
    }

    // MARK: Under it: what went wrong, when it was written, the button, what it costs

    @ViewBuilder
    private func footer(state: SummaryState?, writing: Bool) -> some View {
        let current = state?.current
        let settled = state != nil && done != nil
        let remaining = settled ? period.toUnlock(done: done ?? 0, since: state?.since) : 0
        let short = (offer.left ?? .max) < Self.about
        let why: String? = !settled ? nil
            : remaining > 0
            ? (current != nil || state?.since != nil
                ? AnalyticsWords.plural(remaining, "Write again after {n} more task done \(when)", "Write again after {n} more tasks done \(when)")
                : AnalyticsWords.plural(remaining, "Finish {n} more task \(when) to unlock the summary", "Finish {n} more tasks \(when) to unlock the summary"))
            : short ? "Not enough AI tokens left today. More tomorrow." : nil
        let can = settled && !writing && why == nil
        let cost = offer.left.map { "About \(AnalyticsWords.num(Self.about)) tokens of your \(AnalyticsWords.num($0)) left today." }
            ?? "About \(AnalyticsWords.num(Self.about)) tokens."
        let button = writing || (settled && (current == nil || can))
        let caption: String? = current != nil || writing ? nil : can ? cost : remaining == 0 && why != nil ? "\(why ?? "")." : nil

        VStack(alignment: .leading, spacing: 10) {
            if let problem, !writing {
                Text(problem)
                    .type(Tokens.Typography.footnote, weight: .medium)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("summary.problem")
            }
            if let current, !writing {
                Text("Written \(SummaryWhen.written(current.createdAt)) · \(AnalyticsWords.plural(current.tokens, "{n} token", "{n} tokens"))")
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
            }
            if button {
                writeButton(again: current != nil, writing: writing, can: can, why: why, cost: cost)
            } else if let why {
                Text("\(why).")
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let caption {
                Text(caption)
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, current != nil && !writing ? 14 : 0)
        .overlay(alignment: .top) {
            if current != nil && !writing { Rectangle().fill(.line2).frame(height: 1) }
        }
        .padding(.top, 22)
    }

    private func writeButton(again: Bool, writing: Bool, can: Bool, why: String?, cost: String) -> some View {
        Button {
            guard can else {
                // Off: a tap says why.
                if let why { problem = "\(why)." }
                return
            }
            // The ring goes out from where the button was pressed; without a finger (VoiceOver, a keyboard), a light
            // one from its middle.
            if !reduceMotion {
                if lens.holding { lens.release() } else { lens.tap() }
            }
            write(again: again)
        } label: {
            HStack(spacing: again ? 6 : 8) {
                if writing {
                    Spinner()
                } else {
                    Spark(size: 15)
                }
                Text(writing ? "Writing…" : again ? "Write again" : "Summarize")
                    .lineLimit(1)
            }
        }
        .buttonStyle(SummaryButtonStyle(quiet: again && !writing, enabled: can || writing))
        .pressesLens(lens, enabled: can)
        .accessibilityHint(can ? (again ? cost : "") : why ?? "")
        .accessibilityIdentifier("summary.write")
    }

    private func write(again: Bool) {
        let key = self.key
        let input = self.input
        let backend = model.session.backend
        let when = self.when
        let animation = Motion.choose(Motion.settle, reduceMotion: reduceMotion)
        withAnimation(animation) {
            problem = nil
            fresh = nil
        }
        Task {
            let outcome = await summaries.write(input, key: key, backend: backend)
            withAnimation(animation) {
                switch outcome {
                case .saved(let saved):
                    fresh = saved.id
                    UIAccessibility.post(notification: .announcement, argument: saved.summary.headline)
                case .locked(let done, let need):
                    let n = max(0, need - done)
                    problem = again
                        ? AnalyticsWords.plural(n, "{n} more task to finish \(when) before the next summary.", "{n} more tasks to finish \(when) before the next summary.")
                        : AnalyticsWords.plural(n, "{n} more task to finish \(when) before the summary.", "{n} more tasks to finish \(when) before the summary.")
                case .failed(let failure):
                    problem = failure.summaryProblem
                    UIAccessibility.post(notification: .announcement, argument: failure.summaryProblem)
                case .signedOut:
                    store.onUnauthorized?()
                }
            }
        }
    }
}

/// The summary itself, as plain text (`SummaryBody`): the gist, large; what Claude saw, a line each with a small dot
/// before it; and the one thing to try next, after an arrow. Freshly written, each part comes into focus in turn.
struct SummaryBody: View {
    let summary: SavedSummary
    /// "day", "week", "month" or "year".
    let noun: String
    var fresh = false
    /// Off where the headline is already on show (the history's list).
    var headline = true

    var body: some View {
        let s = summary.summary
        VStack(alignment: .leading, spacing: 0) {
            if headline {
                Text(s.headline)
                    .font(.system(.title3, weight: .semibold))
                    .tracking(-0.27)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(SummaryRise(fresh: fresh, delay: 0))
            }
            if !s.points.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(s.points.enumerated()), id: \.offset) { i, point in
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Circle().fill(.ink3).frame(width: 5, height: 5)
                                .padding(.leading, 4)
                                .frame(width: 22, alignment: .leading)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                                .accessibilityHidden(true)
                            Text(point)
                                .type(Tokens.Typography.body)
                                .foregroundStyle(.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .modifier(SummaryRise(fresh: fresh, delay: 0.14 + Double(i) * 0.09))
                    }
                }
                .padding(.top, headline ? 16 : 0)
            }
            if !s.next.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .regular))
                        .frame(width: 22, alignment: .leading)
                        .accessibilityHidden(true)
                    (Text("Next \(noun): ").fontWeight(.semibold) + Text(s.next))
                        .type(Tokens.Typography.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(.ink)
                .padding(.top, 14)
                .modifier(SummaryRise(fresh: fresh, delay: 0.2 + Double(s.points.count) * 0.09))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "today at 10:42 AM", "Nov 3, 9:05 PM", "Dec 30, 2025, 6:12 PM" (`writtenAt` in SummaryBody.tsx).
enum SummaryWhen {
    static func written(_ iso: String, now: Date = .now) -> String {
        guard let d = (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(iso, strategy: Date.ISO8601FormatStyle())) else { return "" }
        let time = Dates.time(d)
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return "today at \(time)" }
        let day = DayKey(d)
        let year = cal.component(.year, from: d) != cal.component(.year, from: now) ? Dates.yearAfter(day.year) : ""
        return "\(Dates.short(day))\(year), \(time)"
    }
}

/// While Claude reads: the shape of what it will write (the gist, a few lines of what it saw), with light passing over
/// it (still with Reduce Motion).
private struct SummarySkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            bar(0.94, height: 16)
            bar(0.58, height: 16).padding(.top, 11)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 9) {
                        bar(i == 3 ? 0.86 : 0.92, height: 11)
                        bar(i == 3 ? 0.48 : 0.64, height: 11)
                    }
                }
            }
            .padding(.leading, 22)
            .padding(.top, 22)
        }
        .opacity(lit ? 0.55 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { lit = true }
        }
        .accessibilityHidden(true)
    }

    private func bar(_ fraction: CGFloat, height: CGFloat) -> some View {
        GeometryReader { g in
            Capsule().fill(.line2).frame(width: g.size.width * fraction)
        }
        .frame(height: height)
    }
}

/// Black (white in dark mode) to ask for a summary, the whole width; once one is written, writing it again is the
/// quiet, outlined choice under when it was written. Off, it is faded but still answers a tap (it says why).
private struct SummaryButtonStyle: ButtonStyle {
    let quiet: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: quiet ? 9 : 12, style: .continuous)
        configuration.label
            .type(quiet ? Tokens.Typography.footnote : Tokens.Typography.body, weight: .medium)
            .foregroundStyle(quiet ? Color.ink : .onPrimary)
            .padding(.horizontal, quiet ? 12 : 16)
            .frame(maxWidth: quiet ? nil : .infinity, minHeight: quiet ? 32 : 40)
            .background(quiet ? (configuration.isPressed ? Color.surface3 : .surface) : .primaryFill, in: shape)
            .overlay {
                if quiet { shape.strokeBorder(.line2, lineWidth: 1) }
            }
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && enabled ? 0.98 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            .contentShape(shape)
    }
}

/// The small turning ring on the button while Claude writes (still with Reduce Motion).
private struct Spinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(.foreground.opacity(0.3), lineWidth: 1.5)
            Circle()
                .trim(from: 0, to: 0.25)
                .stroke(.foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(.degrees(turning ? 360 : 0))
        }
        .frame(width: 14, height: 14)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { turning = true }
        }
        .accessibilityHidden(true)
    }
}

/// A line of a fresh summary arriving: up 8 points and in (the web's `summary-in`); a fade with Reduce Motion. A summary
/// read again is simply there.
private struct SummaryRise: ViewModifier {
    let fresh: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || !fresh ? 1 : 0)
            .offset(y: shown || !fresh || reduceMotion ? 0 : 8)
            .onAppear {
                guard fresh else { return }
                withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion).delay(reduceMotion ? 0 : delay)) { shown = true }
            }
    }
}
