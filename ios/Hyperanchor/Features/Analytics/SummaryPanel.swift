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
        // Summaries used to be kept on this device, and could be hidden on the page; they live on the server and in the
        // sidebar now, so the old copies (and the old choice) go.
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("summary:") || key == "summaryHidden" {
            defaults.removeObject(forKey: key)
        }
    }

    nonisolated static func key(account: String, period: Stats.Period, start: DayKey) -> String {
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

    /// A summary just written for `key`: the period shows it, and every period of the account counts one summary more
    /// (History shows once there are two, wherever it's opened).
    func wrote(_ saved: SavedSummary, for key: String, account: String, had: SummaryState?) {
        let total = (states[key]?.total ?? had?.total ?? 0) + 1
        for (other, state) in states where other != key && other.hasPrefix("\(account):") {
            states[other] = SummaryState(current: state.current, since: state.since, total: state.total + 1)
        }
        states[key] = SummaryState(current: saved, since: saved.done, total: total)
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

    /// The period's mark, for the button in the bar.
    func mark(_ key: String) -> SummaryMark {
        writing.contains(key) ? .writing : states[key]?.current != nil ? .written : .none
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

/// The period on screen: no summary yet, one written, or one being written (the button in the bar shows which).
enum SummaryMark: Sendable, Equatable {
    case none, written, writing
}

/// The period Analytics shows, as the summary needs it: which it is, what's done in it, its names, and what the summary
/// would be written from (worked out when it's asked for).
struct SummaryContext {
    let period: Stats.Period
    let start: DayKey
    let current: Bool
    /// Tasks done in the period, as the page counts them (the server counts them again): nil until its tasks have come
    /// (until then nothing is offered, nor said to be missing).
    let done: Int?
    /// The period's name on the page: "This week", "Last month", "Nov 9 – 15".
    let name: String
    /// Its dates: "Nov 9 – 15", "November 2026", "2026".
    let label: String
    let account: String
    let input: @MainActor () -> SummaryInput

    var key: String { SummaryBook.key(account: account, period: period, start: start) }
}

/// Where the AI summary is shown (the web's `Dock`): a sidebar on the right of Analytics on iPad, beside the page where
/// the work area is wide (1100 points and more) and over its right side where it isn't; a sheet on iPhone. The button in
/// the bar opens it. Open or not is kept on iPad (`Preferences.summaryOpen`, as a computer remembers it); the iPhone's
/// sheet opens only when asked.
@MainActor
@Observable
final class SummaryDock {
    static let shared = SummaryDock()

    /// iPhone: the summary's sheet is up.
    var sheet = false
    /// The period on Analytics, published by the page while it is on screen.
    var context: SummaryContext?
    /// The ring of liquid glass the press on Summarize sends over the work area and the sidebar (over the sheet, on
    /// iPhone).
    let lens = LensDriver()

    /// The mark of the period on screen.
    var mark: SummaryMark {
        guard let key = context?.key else { return .none }
        return SummaryBook.shared.mark(key)
    }

    /// How wide the sidebar is.
    static let width: CGFloat = 380
    /// How wide the work area must be for the sidebar to stand beside Analytics (the page keeping room for its two
    /// columns); narrower, it lies over the page's right side.
    static let beside: CGFloat = 1100
}

// MARK: - The button in the bar

/// The button in the bar that opens the summary (`SummaryToggle`): a small square framed like the arrows, in their
/// colors, with Claude's spark — an outline until the period on screen has a summary, filled once it does. Under the
/// iPad's pointer the spark turns a quarter; while Claude writes it breathes and a short arc of ink runs round the frame
/// (still, with Reduce Motion). On iPad, ] opens it too.
struct SummaryToggle: View {
    @Environment(Preferences.self) private var prefs
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    private let dock = SummaryDock.shared

    var body: some View {
        let mark = dock.mark
        // A round glass button, as the bar's others (44 points).
        let side: CGFloat = 44
        Button {
            if sizeClass == .regular {
                withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { prefs.summaryOpen = true }
            } else {
                dock.sheet = true
            }
        } label: {
            SparkMark(filled: mark == .written, breathing: mark == .writing && !reduceMotion, turned: hovering && !reduceMotion,
                      line: Icon.barLine)
                .frame(width: 16, height: 16)
                .foregroundStyle(.ink)
                .frame(width: side, height: side)
                .glassSurface(Circle())
                .overlay {
                    if mark == .writing && !reduceMotion { RunningArc(radius: side / 2) }
                }
                .tapArea(2)
        }
        .buttonStyle(GlassPressStyle())
        .onHover { hovering = $0 }
        .keyboardShortcut("]", modifiers: [])
        .help("Show AI summary")
        .accessibilityLabel(AnalyticsWords.summaryToggle(mark))
        .accessibilityHint("Opens the AI summary")
        .accessibilityShowsLargeContentViewer { Label("AI summary", systemImage: "sparkle") }
        .accessibilityIdentifier("summary.toggle")
    }
}

/// Claude's spark: an outline, or filled; breathing while Claude writes (a quarter turn in and smaller, and back, every
/// 1.6 seconds); a quarter turn, a little larger, under the pointer.
struct SparkMark: View {
    var filled = false
    var breathing = false
    var turned = false
    /// Its line: by default about a ninth of its size, as a medium-to-semibold symbol's (1.76 at 16); in a
    /// glass button the bars' line.
    var line: CGFloat?

    var body: some View {
        Group {
            if breathing {
                TimelineView(.animation) { timeline in
                    let p = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    let half = p < 0.5 ? p * 2 : (1 - p) * 2
                    let f = half * half * (3 - 2 * half)
                    glyph.rotationEffect(.degrees(90 * f)).scaleEffect(1 - 0.22 * f)
                }
            } else {
                glyph
                    .rotationEffect(.degrees(turned ? 90 : 0))
                    .scaleEffect(turned ? 1.12 : 1)
                    .animation(Motion.out(0.6), value: turned)
            }
        }
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        GeometryReader { g in
            ZStack {
                SparkGlyph().fill(.foreground).opacity(filled ? 1 : 0)
                SparkGlyph().stroke(.foreground, style: StrokeStyle(lineWidth: line ?? g.size.width * 0.11, lineCap: .round,
                                                                    lineJoin: .round))
            }
        }
    }
}

/// While Claude writes: a short arc of ink running round the button's frame (pale at its tail, ink at its head).
private struct RunningArc: View {
    let radius: CGFloat

    var body: some View {
        TimelineView(.animation) { timeline in
            let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8 * 360
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    AngularGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: 190 / 360),
                        .init(color: .ink4, location: 290 / 360),
                        .init(color: .ink, location: 352 / 360),
                        .init(color: .clear, location: 1),
                    ], center: .center, angle: .degrees(turn - 90)),
                    lineWidth: 1
                )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - The dock on iPad

extension View {
    /// iPad, around the work area (the bar and the page): on Analytics, the summary's sidebar on the right — beside the
    /// page on a wide work area, the page making room as it slides in; over the page's right side, lifted by a shadow,
    /// on a narrower one — and the lens, which rolls over the work area and the sidebar together. `active`: iPad, on
    /// Analytics, with the summary offered.
    func summaryDock(active: Bool) -> some View {
        modifier(SummaryDockHost(active: active))
    }
}

private struct SummaryDockHost: ViewModifier {
    let active: Bool
    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    private let dock = SummaryDock.shared

    func body(content: Content) -> some View {
        let shown = active && prefs.summaryOpen && dock.context != nil
        let beside = width >= SummaryDock.beside
        HStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .trailing) {
                    if shown && !beside {
                        panel(beside: false)
                            .elevation(Tokens.Shadow.float, in: Rectangle())
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .offset(x: 32)))
                    }
                }
            // Beside the page: it comes in from the right edge, the page making room as it slides in.
            if shown && beside {
                panel(beside: true)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .animation(Motion.choose(Motion.out(shown ? Tokens.Motion.move : Tokens.Motion.base), reduceMotion: reduceMotion), value: shown)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .lensSurface(dock.lens, enabled: active)
    }

    @ViewBuilder
    private func panel(beside: Bool) -> some View {
        if let context = dock.context {
            SummaryPanel(context: context, sheet: false) {
                withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { prefs.summaryOpen = false }
            }
            .id(context.key)
            .frame(width: SummaryDock.width)
            .frame(maxHeight: .infinity)
            .background(.canvas)
            .overlay(alignment: .leading) { Rectangle().fill(.line).frame(width: 1) }
            // Over the page, Esc puts it away, as anything over the page goes.
            .background {
                if !beside {
                    Button("Hide AI summary") {
                        withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { prefs.summaryOpen = false }
                    }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
                }
            }
        } else {
            Color.canvas.frame(width: SummaryDock.width)
        }
    }
}

/// iPhone: the summary in a sheet from the bottom — half the screen at first, the whole of it with a pull — its name on
/// top and the words scrolling under it; the lens plays over the sheet.
struct SummarySheet: View {
    private let dock = SummaryDock.shared

    var body: some View {
        Group {
            if let context = dock.context {
                SummaryPanel(context: context, sheet: true) { dock.sheet = false }
                    .id(context.key)
            }
        }
        .lensSurface(dock.lens)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheetSurface(.sheetGray)
    }
}

// MARK: - The summary

/// The AI summary (AiSummary.tsx): a sidebar on the right of Analytics on iPad, a sheet on iPhone, opened from the bar.
/// It says which period it is about; then, once written, a few plain lines on how the period went, written by Claude
/// from the page's own numbers and task titles, within the day's token allowance, and kept on the server so it reads the
/// same anywhere: the gist, what stood out, and one thing to try next.
///
/// It waits for the period to have something in it: 8 tasks done in a week (32 in a month, 128 in a year), and after
/// each summary as many more again before the next one. Until then a line fills towards it and the button is off (a tap
/// says why). Once there are two summaries, History lists them all. The press on Summarize sends a ring of liquid glass
/// over the page and the sidebar (the sheet, on iPhone); the panel shows the shape of the summary while Claude reads,
/// and the summary comes into focus in its place.
struct SummaryPanel: View {
    let context: SummaryContext
    /// iPhone: in a sheet (closed with a cross); iPad: the sidebar (put away with the sidebar's own sign).
    let sheet: Bool
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var problem: String?
    /// The summary just written here: it comes into focus part by part.
    @State private var fresh: String?
    @State private var history = false
    /// Summarize pressed before the person allowed the AI: the question comes first.
    @State private var askingAI = false
    /// While the ring plays over a picture of the panel, the panel holds what the picture shows; what changed underneath
    /// shows once the picture has gone, so the summary is seen arriving rather than appearing in a cut.
    @State private var held: Shown?

    private let offer = AIOffer.shared
    private let dock = SummaryDock.shared

    private var unlock: SummaryInput.Period { SummaryInput.Period(rawValue: context.period.rawValue) ?? .week }
    private var change: Animation { Motion.choose(Motion.out(), reduceMotion: reduceMotion) }

    /// What the panel shows: what it will be, the shape of a summary while Claude reads, or the summary.
    private enum Shown: Equatable {
        case intro, skeleton
        case summary(SavedSummary)

        var id: String {
            switch self {
            case .intro: "intro"
            case .skeleton: "skeleton"
            case .summary(let s): s.id
            }
        }
    }

    var body: some View {
        let book = SummaryBook.shared
        let state = book.states[context.key]
        let writing = book.writing.contains(context.key)
        let current = state?.current
        // Known: the period's summary state, and what got done in it.
        let settled = state != nil && context.done != nil
        let remaining = settled ? unlock.toUnlock(done: context.done ?? 0, since: state?.since) : 0
        let why = settled ? AnalyticsWords.summaryWhy(context.period, current: context.current, state: state, remaining: remaining, left: offer.left) : nil
        let can = settled && !writing && why == nil
        let actual: Shown = writing ? .skeleton : current.map { .summary($0) } ?? .intro
        let shown = held ?? actual

        VStack(spacing: 0) {
            header(state: state, current: current, writing: writing)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(AnalyticsWords.summaryAbout(name: context.name, label: context.label))
                        .type(Tokens.Typography.caption, weight: .medium)
                        .foregroundStyle(.ink3)
                        .monospacedDigit()
                        .padding(.bottom, 12)
                    Group {
                        switch shown {
                        case .intro: intro(state: state, settled: settled, remaining: remaining)
                        case .skeleton: reading
                        case .summary(let s): SummaryBody(saved: s, fresh: fresh == s.id)
                        }
                    }
                    .id(shown.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                    footer(shown: shown, state: state, current: current, writing: writing, settled: settled,
                           remaining: remaining, why: why, can: can)
                        .padding(.top, 22)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, sheet ? 20 : 28)
                .lensContent(dock.lens)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(sheet ? Color.sheetGray : .canvas)
        .animation(change, value: shown)
        .animation(change, value: problem)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.panel")
        .onChange(of: dock.lens.picture == nil) { _, gone in
            if gone, held != nil { withAnimation(change) { held = nil } }
        }
        .sheet(isPresented: $history) {
            SummaryHistory(today: clock.today) { id in
                SummaryBook.shared.forget(id, account: context.account)
            }
        }
        // Allowed: the summary is written, as if pressed again.
        .aiQuestion(isPresented: $askingAI) {
            if !reduceMotion { dock.lens.tap() }
            write(had: SummaryBook.shared.states[context.key])
        }
    }

    // MARK: The head

    /// Its sign, "AI summary", History (once there are two) and the way to put it away; in line with the bar on iPad.
    private func header(state: SummaryState?, current: SavedSummary?, writing: Bool) -> some View {
        HStack(spacing: 10) {
            SparkMark(filled: current != nil, breathing: writing && !reduceMotion)
                .frame(width: 16, height: 16)
                .foregroundStyle(.ink)
                .frame(width: 20, height: 20)
                .padding(.trailing, -2)
            Text("AI summary")
                .type(Tokens.Typography.callout, weight: .semibold)
                .foregroundStyle(.ink)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                if (state?.total ?? 0) >= 2 {
                    if sheet {
                        GlassIconButton(symbol: Icon.history, label: "History", size: 40) { history = true }
                    } else {
                        HeadButton(label: "History", symbol: Icon.history) { history = true }
                            .help("Every summary written")
                    }
                }
                if sheet {
                    SheetCloseButton(action: onClose)
                        .padding(.leading, 6)
                } else {
                    HeadButton(label: "Hide AI summary", symbol: "sidebar.right", drawn: .sidebarTrailing, action: onClose)
                        .keyboardShortcut("]", modifiers: [])
                        .help("Hide AI summary")
                }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, sheet ? 14 : 12)
        .frame(height: 56)
        .padding(.top, sheet ? 10 : 0)
        .hairline(.bottom)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: What it shows

    /// Before it is written: what it will be, and how far the period has come towards it.
    @ViewBuilder
    private func intro(state: SummaryState?, settled: Bool, remaining: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(AnalyticsWords.summaryLead(context.period, current: context.current))
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if settled && remaining > 0 {
                let need = unlock.unlock
                let have = need - remaining
                HStack(spacing: 12) {
                    GeometryReader { geo in
                        Capsule().fill(.line2)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.ink)
                                    .frame(width: geo.size.width * CGFloat(max(0, have)) / CGFloat(max(1, need)))
                            }
                            .animation(Motion.choose(Motion.out(Tokens.Motion.data), reduceMotion: reduceMotion), value: have)
                    }
                    .frame(height: 6)
                    Text("\(Stats.num(have))/\(Stats.num(need))")
                        .type(Tokens.Typography.footnote, weight: .semibold)
                        .foregroundStyle(.ink)
                        .monospacedDigit()
                }
                .padding(.top, 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Stats.num(have)) of \(Stats.num(need))")
                Text(AnalyticsWords.summaryUnlock(context.period, current: context.current, since: state?.since, remaining: remaining))
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// While Claude reads: "Claude is reading your week…" over the shape of what it will write (the gist, a few lines of
    /// what it saw), with light passing over it.
    private var reading: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(AnalyticsWords.summaryReading(context.period))
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink2)
                .padding(.bottom, 14)
            GeometryReader { geo in
                let w = geo.size.width
                VStack(alignment: .leading, spacing: 0) {
                    Skeleton().frame(width: w * 0.94, height: 16)
                    Skeleton(delay: 0.08).frame(width: w * 0.58, height: 16).padding(.top, 11)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(0..<4, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 9) {
                                Skeleton(delay: 0.16 + Double(i) * 0.12).frame(width: (w - 22) * (i == 3 ? 0.86 : 0.92), height: 11)
                                Skeleton(delay: 0.22 + Double(i) * 0.12).frame(width: (w - 22) * (i == 3 ? 0.48 : 0.64), height: 11)
                            }
                        }
                    }
                    .padding(.leading, 22)
                    .padding(.top, 22)
                }
            }
            .frame(height: 16 + 11 + 16 + 22 + 4 * (11 + 9 + 11) + 3 * 16)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Under it

    /// What went wrong, when it was written, the button (or why there is none), what it costs.
    @ViewBuilder
    private func footer(shown: Shown, state: SummaryState?, current: SavedSummary?, writing: Bool, settled: Bool,
                        remaining: Int, why: String?, can: Bool) -> some View {
        // Once written, the button only shows when another summary can be asked for (or while one is being written).
        let button = writing || (settled && (current == nil || can))
        // Under the first summary's button: what it costs, or why there are no tokens for it (the meter above says how
        // many tasks are still to go).
        let caption: String? = current != nil || writing ? nil
            : can ? AnalyticsWords.summaryPrice(left: offer.left)
            : remaining == 0 ? why.map(Self.sentence) : nil
        let isSummary = if case .summary = shown { true } else { false }
        VStack(alignment: .leading, spacing: 10) {
            if let problem, !writing {
                Text(problem)
                    .type(Tokens.Typography.footnote, weight: .medium)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let current, !writing {
                Text(AnalyticsWords.summaryMeta(current, today: clock.today))
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if button {
                summarize(again: current != nil, writing: writing, can: can, why: why, state: state)
            } else if let why {
                Text(Self.sentence(why))
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let caption {
                Text(caption)
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, isSummary ? 14 : 0)
        .hairline(.top, color: isSummary ? .line2 : .clear)
    }

    /// Summarize (black, across the panel) before the first summary; Write again (the quiet choice, under when it was
    /// written) once there is one; "Writing…" with a turning ring while Claude writes.
    private func summarize(again: Bool, writing: Bool, can: Bool, why: String?, state: SummaryState?) -> some View {
        Button {
            press(can: can, why: why, state: state, writing: writing)
        } label: {
            HStack(spacing: again ? 6 : 8) {
                if writing {
                    TurningRing()
                } else {
                    SparkMark()
                        .frame(width: 15, height: 15)
                }
                Text(writing ? "Writing…" : again ? "Write again" : "Summarize")
                    .lineLimit(1)
            }
        }
        .buttonStyle(SummaryButtonStyle(quiet: again, off: !can && !writing))
        .pressesLens(dock.lens, enabled: can && AIConsent.shared.granted)
        // The pointer over it says why it's off, or what it costs.
        .help(why.map(Self.sentence) ?? (can ? AnalyticsWords.summaryPrice(left: offer.left) : ""))
        .accessibilityHint(why.map(Self.sentence) ?? "")
        .accessibilityIdentifier("summary.write")
    }

    /// A sentence ends with one full stop.
    private static func sentence(_ s: String) -> String { s.hasSuffix(".") ? s : s + "." }

    // MARK: Writing

    private func press(can: Bool, why: String?, state: SummaryState?, writing: Bool) {
        guard can else {
            if let why {
                // Off: the tap says why.
                say(Self.sentence(why))
            } else if state == nil, !writing {
                // The server hasn't said yet whether the period is ready (offline, say): ask again.
                let backend = model.session.backend
                let context = context
                Task {
                    if await !SummaryBook.shared.load(backend, account: context.account, period: context.period, start: context.start) {
                        say(AIFailure.offline.summaryProblem)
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
        // from its middle. While it plays over a picture, the panel holds still under it.
        if !reduceMotion {
            if dock.lens.holding { dock.lens.release() } else { dock.lens.tap() }
            if dock.lens.picture != nil {
                let state = SummaryBook.shared.states[context.key]
                held = state?.current.map { .summary($0) } ?? .intro
            }
        }
        write(had: state)
    }

    private func say(_ text: String) {
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { problem = text }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func write(had: SummaryState?) {
        let book = SummaryBook.shared
        let context = context
        let key = context.key
        guard !book.writing.contains(key) else { return }
        let input = context.input()
        let backend = model.session.backend
        let change = self.change
        let show = { (text: String) in
            withAnimation(change) { problem = text }
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        withAnimation(change) {
            problem = nil
            fresh = nil
            book.began(key)
        }
        Task {
            do {
                let answer = try await backend.summarize(input)
                guard let saved = answer.saved else { throw AIFailure.failed }
                withAnimation(change) {
                    book.wrote(saved, for: key, account: context.account, had: had)
                    book.ended(key)
                    fresh = saved.id
                }
                offer.left(answer.left)
                UIAccessibility.post(notification: .announcement, argument: answer.summary.headline)
                return
            } catch let locked as SummaryLocked {
                // The server counts the period's tasks itself: its numbers stand.
                show(AnalyticsWords.summaryLocked(context.period, current: context.current, written: had?.current != nil,
                                                  need: locked.need, done: locked.done))
            } catch let failure as AIFailure {
                show(failure.summaryProblem)
                if failure == .limit { offer.left(0) }
            } catch APIError.unauthorized {
                store.onUnauthorized?()
            } catch {
                show(AIFailure.failed.summaryProblem)
            }
            withAnimation(change) { book.ended(key) }
        }
    }
}

/// The summary itself, as plain text (SummaryBody.tsx): the gist, large; what Claude saw, a line each with a small dot
/// before it; and the one thing to try next, after an arrow. Freshly written, each part comes into focus in turn, out
/// of a soft blur, settling up into place (with Reduce Motion it fades in). The history shows a summary the same way,
/// without its gist (on show there already).
struct SummaryBody: View {
    let saved: SavedSummary
    var fresh = false
    var headline = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    /// When each part starts coming into focus, in seconds: the headline, each point, then the next step.
    private var delays: [Double] {
        let n = saved.summary.points.count
        return [0] + (0..<n).map { 0.14 + Double($0) * 0.09 } + [0.2 + Double(n) * 0.09]
    }

    /// How long one part takes to come into focus.
    private static let focus: Double = 0.62
    private var arriving: Bool { fresh && !reduceMotion }
    /// How long the whole summary takes to arrive: the last part's delay, and its own focus.
    private var arrival: Double { (delays.last ?? 0) + Self.focus }

    var body: some View {
        let s = saved.summary
        VStack(alignment: .leading, spacing: 0) {
            if headline {
                Text(s.headline)
                    .type(Tokens.Typography.title2, weight: .semibold)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(part(0))
            }
            if !s.points.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(s.points.enumerated()), id: \.offset) { i, point in
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Circle().fill(.ink3)
                                .frame(width: 5, height: 5)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                                .padding(.leading, 4)
                                .frame(width: 22, alignment: .leading)
                                .accessibilityHidden(true)
                            Text(point)
                                .type(Tokens.Typography.body)
                                .lineSpacing(2)
                                .foregroundStyle(.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .modifier(part(i + 1))
                    }
                }
                .padding(.top, headline ? 16 : 0)
            }
            if !s.next.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.ink)
                        .frame(width: 22, alignment: .leading)
                        .accessibilityHidden(true)
                    (Text(AnalyticsWords.next(saved.period)).fontWeight(.semibold) + Text(" " + s.next))
                        .type(Tokens.Typography.body)
                        .lineSpacing(2)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 14)
                .modifier(part(delays.count - 1))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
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

    private func part(_ index: Int) -> InFocus {
        InFocus(progress: arriving && !arrived ? 0 : 1, delay: delays.indices.contains(index) ? delays[index] : 0,
                total: arrival, plain: !arriving)
    }
}

/// `ease-out` (0.2, 0.8, 0.2, 1) at `t`, held to 0…1: how far a part has come into focus.
private func focusEase(_ t: Double) -> Double {
    UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
        .value(at: min(1, max(0, t)))
}

/// A part coming into focus as the summary arrives: `progress` runs from 0 to 1 over the arrival (`total` seconds), and
/// this part comes from `delay` on, out of an 8-point blur and 8 points lower, over 0.62 seconds, easing out (the web's
/// `summary-in`). `plain`: shown as it is.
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

/// The small buttons in the summary's head (History, and the way to put it away): gray, a soft gray under the finger or
/// the pointer; 32 points, with taps that reach 44.
private struct HeadButton: View {
    let label: String
    let symbol: String
    /// Drawn instead of the symbol where the system's is busier (the sidebar's sign); the symbol still names it to the
    /// Large Content Viewer.
    var drawn: LineGlyph.Kind?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let drawn { LineGlyph(drawn) } else { Image(systemName: symbol).font(.system(size: 15, weight: .medium)) }
            }
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(HeadStyle(hovering: hovering))
        .onHover { hovering = $0 }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .padding(.horizontal, -6)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

private struct HeadStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let lit = hovering || configuration.isPressed
        configuration.label
            .foregroundStyle(lit ? Color.ink : .ink3)
            .background(lit ? Color.line : .clear, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .animation(.easeOut(duration: Tokens.Motion.fast), value: lit)
    }
}

/// The summary's button. Summarize: black (white in dark mode), across the panel, 40 points tall. Write again: the quiet
/// choice, white with a gray edge, 32 points tall with taps that reach 44. Dimmed while the summary waits (a tap then
/// says why); "Writing…" stays at full strength.
private struct SummaryButtonStyle: ButtonStyle {
    let quiet: Bool
    let off: Bool

    /// The app's capsules (`PrimaryButtonStyle`, `SecondaryButtonStyle`) drawn by hand, so the lens can follow the press:
    /// the ink one across the panel, or the small glass one.
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(quiet ? .token(Tokens.Typography.footnote, weight: .semibold) : .body.weight(.semibold))
            .foregroundStyle(quiet ? Color.ink : .onPrimary)
            .padding(.horizontal, quiet ? 14 : 20)
            .frame(maxWidth: quiet ? nil : .infinity)
            .frame(height: quiet ? 34 : 50)
            .background {
                if quiet {
                    Color.clear.glassSurface(Capsule())
                } else {
                    Capsule().fill(Color.primaryFill)
                }
            }
            .opacity(off ? 0.4 : configuration.isPressed && !quiet ? 0.86 : 1)
            .scaleEffect(configuration.isPressed && !off ? 0.98 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            .padding(.vertical, quiet ? 6 : 2)
            .contentShape(Rectangle())
            .padding(.vertical, quiet ? -6 : -2)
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
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}
