import SwiftUI

/// Claude's guess of the size of the task being written (`POST /api/tasks/size`). The words are asked about once they
/// rest for a moment (600 ms, three letters or more), and never twice: an answer is kept for those words, and an answer
/// for words that have changed since is kept but not shown. Nothing shows offline, past today's tokens, or where the
/// server doesn't guess sizes (after "not configured" or "limit" it stops asking). The person's pick wins and is kept
/// until the task is added. A task added before its guess came gets the guess when it comes, unless it was sized
/// meanwhile.
@MainActor
@Observable
final class SizeGuesser {
    typealias Ask = @Sendable (String) async throws -> SizeGuess

    /// The task being written: one at a time, and on iPhone the bar keeps its words from page to page.
    static let shared = SizeGuesser()

    /// The guess shown beside the words (for them, or for the words just before them until theirs comes).
    private(set) var guess: SizeGuess?
    /// The person's pick: it wins over the guess until the task is added.
    private(set) var picked: TaskSize?

    /// The size the new task gets: the pick, or else the guess.
    var size: TaskSize? { picked ?? guess?.size }

    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private let allowed: @MainActor () -> Bool
    @ObservationIgnored private var ask: Ask?
    @ObservationIgnored private var account: String?
    /// The words as they are now, in the form they're asked about ("" under three letters).
    @ObservationIgnored private var words = ""
    @ObservationIgnored private var known: [String: SizeGuess] = [:]
    @ObservationIgnored private var asking: [String: Task<SizeGuess?, Never>] = [:]
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// The server said no for good (not configured, or no tokens left today).
    @ObservationIgnored private var stopped = false

    init(pause: Duration = .milliseconds(600), allowed: @escaping @MainActor () -> Bool = SizeGuesser.offered) {
        self.pause = pause
        self.allowed = allowed
    }

    /// Whether the server guesses sizes and there are tokens left for it (until it has said, it does).
    static func offered() -> Bool {
        AIOffer.shared.usage?.features?.size != false && AIOffer.shared.left != 0
    }

    /// The server to ask, for this account: another account starts afresh (its guesses and its past tasks are its own).
    func use(account: String?, ask: @escaping Ask) {
        if account != self.account {
            forget()
            self.account = account
        }
        self.ask = ask
    }

    /// The words, each time they change.
    func write(_ text: String) {
        let key = Self.key(text)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { picked = nil }
        guard key != words else { return }
        words = key
        waiting?.cancel()
        waiting = nil
        guard !key.isEmpty else {
            guess = nil
            return
        }
        if let answer = known[key] {
            guess = answer
            return
        }
        guard ask != nil, !stopped, allowed() else { return }
        let title = Self.title(text)
        waiting = Task { [weak self, pause] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self else { return }
            let answer = await self.answer(key, title)
            guard !Task.isCancelled, let answer, self.words == key else { return }
            self.guess = answer
        }
    }

    /// The person picked a size: it is the task's, whatever the guess.
    func pick(_ size: TaskSize) {
        picked = size
    }

    /// The task was added (with `size` as it was then): the next one starts afresh. If it had no size yet, the guess on
    /// its way for its words — or one asked for now — is put on it when it comes (`apply`).
    func added(_ title: String, sized: Bool, apply: @escaping @MainActor (TaskSize) -> Void) {
        let key = Self.key(title)
        clear()
        guard !sized, !key.isEmpty, ask != nil, !stopped, allowed() else { return }
        Task { [weak self] in
            guard let answer = await self?.answer(key, Self.title(title)) else { return }
            apply(answer.size)
        }
    }

    /// Nothing is being written any more (the words were added or let go).
    func clear() {
        waiting?.cancel()
        waiting = nil
        words = ""
        guess = nil
        picked = nil
    }

    /// The answer for `key`: known already, on its way, or asked for now.
    private func answer(_ key: String, _ title: String) async -> SizeGuess? {
        if let answer = known[key] { return answer }
        let question: Task<SizeGuess?, Never>
        if let asked = asking[key] {
            question = asked
        } else {
            guard let ask else { return nil }
            question = Task { [weak self] in
                do {
                    return try await ask(title)
                } catch let failure as AIFailure {
                    self?.failed(failure)
                    return nil
                } catch {
                    return nil
                }
            }
            asking[key] = question
        }
        let answer = await question.value
        asking[key] = nil
        guard let answer else { return nil }
        if known.count > 200 { known.removeAll() }
        known[key] = answer
        if let left = answer.left { AIOffer.shared.left(left) }
        return answer
    }

    private func failed(_ failure: AIFailure) {
        if failure == .notConfigured || failure == .limit { stopped = true }
    }

    /// Everything about the last account's words.
    private func forget() {
        clear()
        known = [:]
        asking.values.forEach { $0.cancel() }
        asking = [:]
        stopped = false
    }

    // MARK: Words

    /// The words as they're asked about: trimmed, spaces made single, any case; "" under three letters.
    static func key(_ text: String) -> String {
        let words = title(text).lowercased()
        return words.count < 3 ? "" : words
    }

    /// The title as the server gets it: trimmed, with single spaces.
    static func title(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The sentence under the sizes: Claude's guess explained, or — once the person has picked — what Claude guessed.
    static func footer(_ guess: SizeGuess?, picked: TaskSize?, today: DayKey) -> String? {
        guard let guess else { return nil }
        guard picked == nil else { return "Your pick. Claude guessed \(guess.size.word.lowercased())." }
        return sentence(guess, today: today)
    }

    /// "Claude's guess: about an hour, like “Hero section copy” on Nov 16." (or just "Claude's guess: about an hour.").
    static func sentence(_ guess: SizeGuess, today: DayKey) -> String {
        guard let like = guess.like else { return "Claude's guess: \(guess.size.time)." }
        let day = Dates.short(like.date) + (like.date.year != today.year ? ", \(like.date.year)" : "")
        return "Claude's guess: \(guess.size.time), like “\(like.title)” on \(day)."
    }
}

extension View {
    /// Where a task is written: Claude's size guesses ask the signed-in account's server.
    func sizeGuesses() -> some View { modifier(SizeGuesses()) }
}

private struct SizeGuesses: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.task(id: model.session.accountID) {
            let backend = model.session.backend
            SizeGuesser.shared.use(account: model.session.accountID) { try await backend.guessSize(title: $0) }
        }
    }
}

/// The size of the task being written, beside its words: tapped, the six sizes ("How big is it?") with Claude's guess
/// explained under them. iPad's line at the top of the day (`.full`): "[M] Some effort  Claude's guess", as the web's;
/// iPhone's bar (`.compact`): the tag alone, where every point of the field counts. Shows once there is a guess or a pick.
struct SizeGuessChip: View {
    enum Look { case full, compact }

    let guesser: SizeGuesser
    var look: Look = .full

    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let size = guesser.size {
                Menu {
                    SizeOptions(current: size, pick: { guesser.pick($0) },
                                footer: SizeGuesser.footer(guesser.guess, picked: guesser.picked, today: clock.today))
                } label: {
                    label(size)
                }
                // XS to XXL top to bottom and the guess explained at the foot, also where it opens upward (the bar).
                .menuOrder(.fixed)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .accessibilityLabel(spoken(size))
                .accessibilityHint("Changes how big it is")
                .accessibilityIdentifier("composer.size")
                .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: guesser.size)
        .sensoryFeedback(.impact(weight: .light), trigger: guesser.picked) { _, now in now != nil }
    }

    @ViewBuilder
    private func label(_ size: TaskSize) -> some View {
        switch look {
        case .full:
            HStack(spacing: 9) {
                SizeTag(size: size)
                Text(size.word)
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.ink)
                if guesser.picked == nil {
                    Text("Claude's guess")
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 11)
            .frame(minHeight: 34)
            .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(.line2, lineWidth: 1) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        case .compact:
            SizeTag(size: size)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }

    /// "Size M: Some effort, Claude's guess" (the web's words).
    private func spoken(_ size: TaskSize) -> String {
        "Size \(size.tag): \(size.word)" + (guesser.picked == nil ? ", Claude's guess" : "")
    }
}
