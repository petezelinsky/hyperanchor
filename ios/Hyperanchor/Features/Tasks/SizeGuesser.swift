import SwiftUI

/// Claude's guess of the size of the task being written (`ComposerSize` and `guessSize` in src/components): the words are
/// asked about a moment after typing stops (550 ms, three letters or more), and words asked about before are answered
/// from memory. The guess shows at the end of the field; one made for words since changed shows faintly until the new
/// one comes. The person's pick wins and stays, and nothing is asked after it. The new task takes the pick, or a guess
/// made for its very words; otherwise it is sized in the background (`SizeGuessing`). Nothing is asked where Claude may
/// not guess (the AI not allowed, size guesses turned off in Settings, or a server without the key) or while the server
/// has said to wait (`SizeHold`).
@MainActor
@Observable
final class SizeGuesser {
    typealias Ask = @Sendable (String) async throws -> SizeGuess

    /// The task being written: one at a time, and on iPhone the bar keeps its words from page to page.
    static let shared = SizeGuesser()

    /// Claude's latest guess, and the words it was made for.
    private(set) var guess: SizeGuess?
    private(set) var guessFor = ""
    /// The person's pick: it wins over the guess, and stays until the task is added.
    private(set) var picked: TaskSize?
    /// The words as they are now, as two titles are compared (`key`).
    private(set) var words = ""
    /// Whether Claude may guess (set with the account): the person hasn't turned it off and the server can.
    private var gate: @MainActor () -> Bool = { false }

    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var ask: Ask?
    @ObservationIgnored private var account: String?
    /// Titles already guessed: the same words are never asked about twice.
    @ObservationIgnored private var known: [String: SizeGuess] = [:]
    @ObservationIgnored private var waiting: Task<Void, Never>?

    init(pause: Duration = .milliseconds(550)) {
        self.pause = pause
    }

    /// Claude may guess.
    var sizing: Bool { gate() }
    /// The guess was made for the words as they are now.
    var fresh: Bool { guess != nil && guessFor == words }
    /// The size shown: the pick, or Claude's guess.
    var size: TaskSize? { picked ?? (sizing ? guess?.size : nil) }
    /// What the new task takes with it: the pick (the person's), or a guess made for its very words (Claude's). Otherwise
    /// nothing, and the task is sized in the background.
    var taken: SizeChange? {
        if let picked { return .to(picked, by: .me) }
        guard let guess, fresh, sizing else { return nil }
        return .to(guess.size, by: .ai)
    }
    /// The parts Claude offers for a big task, which go with it when it is added (whatever size it ends up with: the
    /// task keeps them only while it is big), from a guess made for its very words.
    var takenSplit: [SplitPart]? { fresh && sizing ? guess?.split : nil }
    /// The sentence under the sizes.
    var footer: String? { size == nil ? nil : Self.footer(guess, picked: picked) }

    /// The server to ask for this account, and whether Claude may guess: another account starts afresh.
    func use(account: String?, sizing: @escaping @MainActor () -> Bool, ask: @escaping Ask) {
        if account != self.account || self.ask == nil {
            forget()
            self.account = account
            gate = sizing
        }
        self.ask = ask
    }

    /// The words, each time they change.
    func write(_ text: String) {
        let key = Self.key(text)
        guard key != words else { return }
        words = key
        // An emptied field starts over: on iPhone the bar stays, and its next words are another task.
        if key.isEmpty { picked = nil }
        waiting?.cancel()
        waiting = nil
        guard picked == nil, sizing else { return }
        guard key.count >= 3 else {
            guess = nil
            guessFor = ""
            return
        }
        guard guessFor != key else { return }
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Asked a moment after typing stops; an answer for words since changed is dropped.
        waiting = Task { [weak self, pause] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let answer = await self?.answer(key, title), !Task.isCancelled, let self else { return }
            self.guess = answer
            self.guessFor = key
        }
    }

    /// The person picked a size: it is the task's, whatever Claude guesses.
    func pick(_ size: TaskSize) {
        waiting?.cancel()
        waiting = nil
        picked = size
    }

    /// The task was added, or the words let go: the next one starts afresh.
    func clear() {
        waiting?.cancel()
        waiting = nil
        guess = nil
        guessFor = ""
        picked = nil
        words = ""
    }

    /// Claude's guess for `title`: from memory, or asked for now; nil when there's none to be had just now.
    private func answer(_ key: String, _ title: String) async -> SizeGuess? {
        if let hit = known[key] { return hit }
        guard !SizeHold.holding, let ask else { return nil }
        do {
            let guess = try await ask(title)
            if known.count > 300 { known.removeAll() }
            known[key] = guess
            return guess
        } catch {
            // The day's guesses used up, or a busy server (or one without the key): every guess waits a while.
            // Anything else is just no guess this time.
            if !Task.isCancelled, let failure = error as? AIFailure, Self.holds(failure) { SizeHold.hold(after: failure) }
            return nil
        }
    }

    /// The refusals that hold the guesses off (429 and 503 on the web).
    static func holds(_ failure: AIFailure) -> Bool {
        failure == .limit || failure == .busy || failure == .notConfigured
    }

    /// Everything about the last account's words.
    private func forget() {
        clear()
        known = [:]
    }

    // MARK: Words

    /// A title, the way two writings of it are told to be the same (`sameTitle` in src/lib/sizes.ts): case, spaces and
    /// punctuation aside.
    static func key(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }

    /// The sentence under the sizes: Claude's guess explained, or — once the person has picked — what Claude guessed.
    static func footer(_ guess: SizeGuess?, picked: TaskSize?) -> String? {
        guard let guess else { return nil }
        guard picked == nil else { return tr("Your pick. AI guessed {word}.", ["word": guess.size.word.lowercased()]) }
        return sentence(guess)
    }

    /// "Claude's guess: about an hour, like “Hero section copy” on Nov 16." (or just "Claude's guess: about an hour.").
    static func sentence(_ guess: SizeGuess) -> String {
        guard let like = guess.like else { return tr("AI guess: {time}.", ["time": guess.size.time]) }
        return tr("AI guess: {time}, like “{title}” on {date}.", ["time": guess.size.time, "title": quote(like.title), "date": Dates.short(like.date)])
    }

    /// A title in a sentence: one line, not too long.
    static func quote(_ title: String) -> String {
        guard title.count > 40 else { return title }
        var cut = String(title.prefix(39))
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut + "…"
    }
}

extension View {
    /// Where a task is written: Claude's size guesses ask the signed-in account's server, where the person allowed the AI
    /// and wants them (Settings) and the server can make them (it has the key speaking uses, as the web asks).
    func sizeGuesses() -> some View { modifier(SizeGuesses()) }
}

extension Binding where Value == String {
    /// The same words, told to the size guesser as they are typed. (Not in `onChange`, which comes after the event: with Return in the
    /// same moment as the last letters, as when the keyboard puts a word right, it told of words already added, and their size
    /// stayed in the empty field.)
    @MainActor
    func sized() -> Binding<String> {
        let words = self
        return Binding(get: { words.wrappedValue }, set: {
            words.wrappedValue = $0
            SizeGuesser.shared.write($0)
        })
    }
}

private struct SizeGuesses: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.task(id: model.session.accountID) {
            let backend = model.session.backend
            let prefs = model.prefs
            SizeGuesser.shared.use(account: model.session.accountID, sizing: { prefs.sizeGuesses && AIOffer.shared.voice == true && AIConsent.shared.granted }) {
                try await backend.guessSize(title: $0)
            }
        }
    }
}

/// The size of the task being written, at the end of its field (the web's `ComposerSize`): Claude's guess or the
/// person's pick, a tap away from the six sizes ("How big is it?") with the guess explained under them. A guess made for
/// words since changed shows faintly until the new one comes.
/// - `.full`, iPad's line at the top of the day (the web's from md up): "[M] Some effort  Claude's guess".
/// - `.word`, a narrow window's line: "[M] Some effort"; `.tag`, the tag alone in the same chip, where there's no room.
/// - `.compact`, a card on the board and iPhone's bar: the tag alone. On a card a dash holds its place while Claude may
///   guess (`placeholder`), so nothing moves when the guess comes.
struct SizeGuessChip: View {
    enum Look { case full, word, tag, compact }

    let guesser: SizeGuesser
    var look: Look = .full
    var placeholder = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Claude's guess (not the person's pick).
    private var guessed: Bool { guesser.picked == nil }

    var body: some View {
        Group {
            if guesser.size != nil || (placeholder && guesser.sizing) {
                if look == .compact {
                    menu.help(guesser.size.map(SizeTag.tip) ?? tr("How big is it?"))
                } else {
                    menu
                }
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: guesser.size)
    }

    private var menu: some View {
        Menu {
            SizeOptions(current: guesser.size, pick: {
                guesser.pick($0)
                Haptics.select()
            }, footer: guesser.footer)
        } label: {
            label(guesser.size)
                // A guess for words since changed shows faintly until the new one comes.
                .opacity(guessed && !guesser.fresh ? 0.45 : 1)
                .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: guesser.fresh)
        }
        // XS to XXL top to bottom and the guess explained at the foot, also where it opens upward (the bar).
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(SizeTag.spoken(guesser.size, guessed: guessed))
        .accessibilityHint(guesser.size == nil ? tr("Set it") : tr("Change"))
        .accessibilityIdentifier("composer.size")
        .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
    }

    @ViewBuilder
    private func label(_ size: TaskSize?) -> some View {
        switch look {
        case .full, .word, .tag:
            HStack(spacing: 9) {
                SizeTag(size: size)
                if let size, look != .tag {
                    Text(size.word)
                        .font(.token(Tokens.Typography.footnote, weight: .medium))
                        .foregroundStyle(.ink)
                }
                if look == .full, guessed {
                    Text(tr("AI guess"))
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, look == .tag ? 9 : 13)
            .frame(minHeight: 34)
            .overlay { Capsule().strokeBorder(.line2, lineWidth: 1) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        case .compact:
            SizeTag(size: size)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }
}
