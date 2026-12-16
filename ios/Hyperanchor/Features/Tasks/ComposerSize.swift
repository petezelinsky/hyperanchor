import SwiftUI

/// A new task's size while it is written (the web's `ComposerSize`): Claude guesses it from the words so far, a moment
/// after typing stops, and the guess shows at the end of the field. A tap opens "How big is it?"; the person's pick wins
/// and stays. The task takes the pick, or a guess made for its very words (a guess for words since changed isn't taken:
/// the task is sized in the background instead), with the parts Claude offers when it ends up big.
@MainActor
@Observable
final class ComposerSize {
    /// Claude's guess, and the words it was made for.
    private(set) var guess: SizeGuess?
    private(set) var guessWords = ""
    /// The person's pick, which wins.
    private(set) var pick: Int?
    /// The words so far, as titles are compared.
    private(set) var words = ""

    @ObservationIgnored private var asking: Task<Void, Never>?

    /// The size shown: the pick, or the guess while guesses are on.
    func size(sizing: Bool) -> Int? { pick ?? (sizing ? guess?.size : nil) }

    /// The guess was made for the words as they are now.
    var fresh: Bool { guess != nil && guessWords == words }

    /// The words changed: Claude is asked again a moment after typing stops (not for fewer than three letters, nor
    /// once the person has picked).
    func typed(_ title: String, sizing: Bool, guesser: SizeGuesser) {
        let now = Sizes.sameTitle(title)
        guard now != words else { return }
        words = now
        asking?.cancel()
        guard sizing, pick == nil else { return }
        if now.count < 3 {
            guess = nil
            guessWords = ""
            return
        }
        if guessWords == now { return }
        asking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled else { return }
            let answer = await guesser.guess(title)
            guard !Task.isCancelled, let self, let answer, self.words == now else { return }
            self.guess = answer
            self.guessWords = now
        }
    }

    func choose(_ size: Int) { pick = size }

    /// What the new task takes with it: its size (the pick, or the guess for its very words) and the parts Claude
    /// offers for those words, kept only when it is big.
    func taken(sizing: Bool) -> (size: TaskSize?, split: [SplitPart]?) {
        let split = fresh && sizing ? guess?.split : nil
        let size: TaskSize?
        if let pick {
            size = TaskSize(pick, by: .me)
        } else if fresh, sizing, let g = guess {
            size = TaskSize(g.size, by: .ai)
        } else {
            size = nil
        }
        guard let size else { return (nil, nil) }
        return (size, size.value >= Parts.splitFrom ? split : nil)
    }

    /// A new task starts afresh.
    func reset() {
        asking?.cancel()
        asking = nil
        guess = nil
        guessWords = ""
        pick = nil
        words = ""
    }

    /// The quiet line under the sizes: what Claude guessed and why, or that the size is the person's own.
    func note(sizing: Bool) -> String? {
        guard let size = size(sizing: sizing) else { return nil }
        if pick == nil {
            if let like = guess?.like {
                return "Claude's guess: \(Sizes.times[size]), like “\(Self.quote(like.title))” on \(Dates.short(like.date))."
            }
            return "Claude's guess: \(Sizes.times[size])."
        }
        if let guess { return "Your pick. Claude guessed \(Sizes.words[guess.size].lowercased())." }
        return nil
    }

    /// A title in a sentence: one line, not too long.
    private static func quote(_ s: String) -> String {
        s.count > 40 ? String(s.prefix(39)).trimmingCharacters(in: .whitespaces) + "…" : s
    }
}

/// The new task's size at the end of its field: the tag, its word and "Claude's guess" while it is one (`compact`: the
/// tag alone). Nothing until there is a size. A tap opens "How big is it?".
struct ComposerSizeButton: View {
    let model: ComposerSize
    let sizing: Bool
    var compact = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let size = model.size(sizing: sizing) {
            let guessed = model.pick == nil
            Menu {
                SizeChoices(current: size, note: model.note(sizing: sizing)) { model.choose($0) }
            } label: {
                face(size, guessed: guessed)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .transition(.opacity)
            .accessibilityLabel(SizeTag.label(size, by: guessed ? .ai : .me))
            .accessibilityIdentifier("composer.size")
        }
    }

    @ViewBuilder
    private func face(_ size: Int, guessed: Bool) -> some View {
        // A guess for words since changed shows faintly until the new one comes.
        let faint = guessed && !model.fresh
        if compact || typeSize.isAccessibilitySize {
            SizeTag(size: size)
                .opacity(faint ? 0.45 : 1)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        } else {
            HStack(spacing: 9) {
                SizeTag(size: size)
                Text(Sizes.words[size])
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.ink)
                if guessed {
                    Text("Claude's guess")
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .opacity(faint ? 0.45 : 1)
            .padding(.horizontal, 11)
            .frame(height: 34)
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
    }
}

extension View {
    /// Behind every page with tasks: the goals are read once the account is open (tasks name their goal, Today offers
    /// the week's steps), and Claude sizes the tasks that have none, a batch at a time, where the server offers it and
    /// the person hasn't turned it off (`Preferences.sizeGuesses`).
    func taskHelpers() -> some View { modifier(TaskHelpers()) }
}

private struct TaskHelpers: ViewModifier {
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(SizeGuesser.self) private var sizes
    @Environment(Preferences.self) private var prefs
    @Environment(TodayClock.self) private var clock

    private struct Key: Equatable {
        var on: Bool
        var unsized: Int
        var today: DayKey
    }

    func body(content: Content) -> some View {
        let on = Sizing.on(prefs)
        let unsized = on ? store.tasks.values.reduce(0) { $1.size == nil ? $0 + 1 : $0 } : 0
        content
            .task(id: ObjectIdentifier(goals)) { await goals.load() }
            .onChange(of: Key(on: on, unsized: unsized, today: clock.today), initial: true) { _, key in
                if key.on { sizes.sizeSoon(store, today: key.today) } else { sizes.reset() }
            }
    }
}

/// Whether Claude guesses sizes: the server offers it (the AI for goals and sizes) and the person hasn't turned it off.
@MainActor
enum Sizing {
    static func on(_ prefs: Preferences) -> Bool {
        prefs.sizeGuesses && AIOffer.shared.goals == true
    }
}
