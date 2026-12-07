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

    /// Asks for several periods at once (today's week, month and year), so switching between them finds each summary
    /// already there.
    func preload(_ backend: Backend, account: String, periods: [(Stats.Period, DayKey)]) async {
        let missing = periods.filter { states[Self.key(account: account, period: $0.0, start: $0.1)] == nil }
        guard !missing.isEmpty,
              let answer = try? await backend.summaryStates(missing.map { "\($0.0.rawValue):\($0.1)" }) else { return }
        for (period, start) in missing {
            let key = Self.key(account: account, period: period, start: start)
            if states[key] == nil, let state = answer["\(period.rawValue):\(start)"] { states[key] = state }
        }
    }

    func keep(_ state: SummaryState, for key: String) { states[key] = state }
    func began(_ key: String) { writing.insert(key) }
    func ended(_ key: String) { writing.remove(key) }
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

/// The AI summary, first on the page: one slim row until it is written — what it will be, and Summarize — then the
/// summary itself in a few lines in its place. A period's summary waits for 8 tasks done in a week (32 in a month,
/// 128 in a year), and as many more after each one; until then the button is dimmed, the row says how many are still to
/// go, and a tap on the button says why. Summaries are kept on the server, so a period shows the one written for it on
/// any device. The press on Summarize sends a ring of liquid glass over the page while Claude reads.
struct SummaryRow: View {
    let period: Stats.Period
    let start: DayKey
    let current: Bool
    /// The period's tasks done, as the page counts them (the server counts them again).
    let done: Int
    /// What the row says until the summary is written: "How this week is going, in a few lines, written by Claude."
    let invitation: String
    let account: String
    let lens: LensDriver
    /// What the server writes the summary from, worked out when it's asked for.
    let input: () -> SummaryInput

    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var problem: String?

    /// About what a summary costs (the server sets this much aside, and counts what it really cost).
    private static let about = 3000
    private let offer = AIOffer.shared

    private var key: String { SummaryBook.key(account: account, period: period, start: start) }
    private var unlock: SummaryInput.Period { SummaryInput.Period(rawValue: period.rawValue) ?? .week }
    /// "this week", or "that week" for one gone by.
    private var when: String { "\(current ? "this" : "that") \(period.rawValue)" }

    private enum Action { case summarize, again, writing }

    var body: some View {
        let book = SummaryBook.shared
        let state = book.states[key]
        let writing = book.writing.contains(key)
        let saved = state?.current
        let remaining = state.map { unlock.toUnlock(done: done, since: $0.since) } ?? 0
        let short = (offer.left ?? .max) < Self.about
        let why = reason(state: state, remaining: remaining, short: short)
        let can = state != nil && !writing && why == nil
        let told = saved != nil && !writing
        // Written: no button until the next one unlocks (then "Write again").
        let action: Action? = writing ? .writing : saved == nil ? .summarize : remaining == 0 ? .again : nil

        VStack(spacing: 0) {
            Group {
                if narrow {
                    // A phone: the summary, once written, takes the card's whole width under the row.
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 12) {
                            mark
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    title
                                    Spacer(minLength: 0)
                                    if let action { button(action, can: can, why: why, state: state) }
                                }
                                .frame(minHeight: 32)
                                if !told {
                                    words(saved: nil, line: line(state: state, writing: writing, remaining: remaining))
                                }
                            }
                        }
                        if told { words(saved: saved, line: "") }
                    }
                } else {
                    HStack(alignment: told ? .top : .center, spacing: 14) {
                        mark
                        VStack(alignment: .leading, spacing: told ? 4 : 0) {
                            title
                            words(saved: told ? saved : nil, line: line(state: state, writing: writing, remaining: remaining))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let action { button(action, can: can, why: why, state: state) }
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, told && !narrow ? 20 : 14)
            .padding(.top, told ? 16 : 13)
            .padding(.bottom, told ? 18 : 13)

            if let problem, !writing {
                Text(problem)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .hairline(.top)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
        .task(id: key) {
            problem = nil
            await SummaryBook.shared.load(model.session.backend, account: account, period: period, start: start)
        }
    }

    // MARK: The parts

    /// The spark in its soft square.
    private var mark: some View {
        SparkGlyph()
            .stroke(.ink2, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
            .frame(width: 15, height: 15)
            .frame(width: 32, height: 32)
            .background(.surface3, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    private var title: some View {
        Text("AI summary")
            .type(Tokens.Typography.body, weight: .semibold)
            .foregroundStyle(.ink)
            .accessibilityAddTraits(.isHeader)
    }

    /// The row's line, or the summary written for the period.
    @ViewBuilder
    private func words(saved: SavedSummary?, line: String) -> some View {
        if let saved {
            Text(paragraph(saved.summary))
                .type(Tokens.Typography.callout)
                .lineSpacing(4)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                .id(saved.id)
        } else {
            Text(line)
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
        }
    }

    /// The summary as a few sentences: its headline (in bold) and points, then, on a line of its own, what to do next.
    private func paragraph(_ s: AISummary) -> AttributedString {
        var lead = AttributedString(Self.sentence(s.headline))
        lead.font = .token(Tokens.Typography.callout, weight: .semibold)
        var out = lead
        for point in s.points where !point.trimmingCharacters(in: .whitespaces).isEmpty {
            out += AttributedString(" " + Self.sentence(point))
        }
        if !s.next.trimmingCharacters(in: .whitespaces).isEmpty {
            var next = AttributedString("\nNext \(period.rawValue): ")
            next.font = .token(Tokens.Typography.callout, weight: .semibold)
            out += next + AttributedString(Self.sentence(s.next))
        }
        return out
    }

    /// A sentence ends with its stop.
    private static func sentence(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return t }
        return ".!?…".contains(last) ? t : t + "."
    }

    /// What the row says before the summary: Claude reading, how close the summary is, or what it will be.
    private func line(state: SummaryState?, writing: Bool, remaining: Int) -> String {
        if writing { return "Claude is reading your \(period.rawValue)…" }
        guard let state, remaining > 0 else { return invitation }
        if state.since != nil {
            return "The next summary unlocks after \(Dates.plural(remaining, "more task")) done \(when)."
        }
        return "Unlocks once \(Dates.plural(unlock.unlock, "task")) \(unlock.unlock == 1 ? "is" : "are") done \(when): \(remaining) to go."
    }

    /// Why the button is off (nil: it isn't).
    private func reason(state: SummaryState?, remaining: Int, short: Bool) -> String? {
        guard let state else { return nil }
        if remaining > 0 {
            return state.current != nil || state.since != nil
                ? "Write again after \(Dates.plural(remaining, "more task")) done \(when)"
                : "Finish \(Dates.plural(remaining, "more task")) \(when) to unlock the summary"
        }
        return short ? "Not enough AI tokens left today. More tomorrow." : nil
    }

    private func button(_ action: Action, can: Bool, why: String?, state: SummaryState?) -> some View {
        Button {
            press(can: can, why: why, state: state)
        } label: {
            HStack(spacing: 7) {
                if action == .writing {
                    TurningRing()
                } else {
                    SparkGlyph()
                        .stroke(.foreground, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 15)
                        .accessibilityHidden(true)
                }
                Text(action == .writing ? "Writing…" : action == .again ? "Write again" : "Summarize")
                    .lineLimit(1)
            }
        }
        .buttonStyle(SummaryButtonStyle(secondary: action == .again, off: !can && action != .writing))
        .fixedSize()
        .pressesLens(lens, enabled: can)
        .accessibilityHint(why.map { Self.sentence($0) } ?? "")
    }

    // MARK: Writing

    private func press(can: Bool, why: String?, state: SummaryState?) {
        let fade = Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)
        guard can else {
            if let why {
                // Off: the tap says why, under the row.
                let said = Self.sentence(why)
                withAnimation(fade) { problem = said }
                UIAccessibility.post(notification: .announcement, argument: said)
            } else if state == nil, !SummaryBook.shared.writing.contains(key) {
                // The server hasn't said yet whether the period is ready: ask again.
                let backend = model.session.backend
                Task {
                    if await !SummaryBook.shared.load(backend, account: account, period: period, start: start) {
                        withAnimation(fade) { problem = AIFailure.offline.summaryProblem }
                    }
                }
            }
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
        let when = self.when
        let animation = Motion.choose(Motion.out(0.46), reduceMotion: reduceMotion)
        let show = { (text: String) in
            withAnimation(animation) { problem = text }
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        withAnimation(animation) {
            problem = nil
            book.began(key)
        }
        Task {
            do {
                let answer = try await backend.summarize(input)
                guard let saved = answer.saved else { throw AIFailure.failed }
                withAnimation(animation) {
                    book.keep(SummaryState(current: saved, since: saved.done, total: (book.states[key]?.total ?? had?.total ?? 0) + 1), for: key)
                    book.ended(key)
                }
                offer.left(answer.left)
                UIAccessibility.post(notification: .announcement, argument: answer.summary.headline)
                return
            } catch let locked as SummaryLocked {
                // The server counts the period's tasks itself: its numbers stand.
                let n = Dates.plural(max(0, locked.need - locked.done), "more task")
                show(had?.current != nil ? "\(n) to finish \(when) before the next summary." : "\(n) to finish \(when) before the summary.")
            } catch let failure as AIFailure {
                show(failure.summaryProblem)
                if failure == .limit { offer.left(0) }
            } catch APIError.unauthorized {
                store.onUnauthorized?()
            } catch {
                show(AIFailure.failed.summaryProblem)
            }
            withAnimation(animation) { book.ended(key) }
        }
    }
}

/// Black (white in dark mode), as the board's button; "Write again" quiet and outlined. 34 points tall, with taps that
/// reach 44. Dimmed while the summary waits (a tap then says why).
private struct SummaryButtonStyle: ButtonStyle {
    let secondary: Bool
    let off: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .type(Tokens.Typography.footnote, weight: .medium)
            .foregroundStyle(secondary ? Color.ink : .onPrimary)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(height: 34)
            .background(secondary ? (configuration.isPressed ? Color.surface3 : .surface) : .primaryFill, in: shape)
            .overlay {
                if secondary { shape.strokeBorder(.line2, lineWidth: 1) }
            }
            .opacity(off ? 0.4 : configuration.isPressed && !secondary ? 0.86 : 1)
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
