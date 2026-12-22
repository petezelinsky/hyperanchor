import SwiftUI

/// First visit, instead of an empty list: the web's welcome, laid out as iOS lays out a first-run offer. The greeting and
/// one line on what Hyperanchor is for, centered; the four moves that matter, each with the mark it has on screen and how
/// it is done here; and the two ways in as the app's two full-width capsules, at the foot of the screen under the thumb
/// (iPad: right under the moves). The whole stands in the middle of the room the bar leaves, and comes in once, in
/// order, as the page first shows. Nothing covers the page: the bar stays where it is.
struct WelcomeNote: View {
    /// Nil: the account has none.
    let name: String?
    let examples: () -> Void
    let own: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageTopInset) private var topInset
    @State private var shown = false

    private var wide: Bool { sizeClass == .regular }

    /// What stands before a move: an SF Symbol, or the app's own Focus mark.
    private enum Mark { case symbol(String), focus }

    /// The moves, said the way they are done on this screen (the iPhone keeps New task and Focus at its foot; the iPad
    /// keeps New task at the top of the list and Focus in the bar).
    private var moves: [(mark: Mark, title: String, how: String)] {
        [
            (.symbol("plus"), "Add what’s on your mind",
             wide ? "Tap New task, at the top of the list." : "Write it in New task, at the bottom."),
            (.symbol("checkmark.circle"), "Tick tasks off as you go", "Tap the circle, or swipe the task right."),
            (.focus, "Stuck? Do one thing at a time",
             wide ? "Tap Focus, at the top right." : "Tap the focus button, at the bottom left."),
            (.symbol("arrow.right"), "Plans change", "Swipe a task left to move it to tomorrow."),
        ]
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    greeting
                        .modifier(WelcomeIn(shown: shown, order: 0, reduceMotion: reduceMotion))
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(Array(moves.enumerated()), id: \.offset) { i, move in
                            row(move)
                                .modifier(WelcomeIn(shown: shown, order: i + 1, reduceMotion: reduceMotion))
                        }
                    }
                    .padding(.top, 36)
                    if wide {
                        buttons
                            .padding(.top, 40)
                            .modifier(WelcomeIn(shown: shown, order: moves.count + 1, reduceMotion: reduceMotion))
                    }
                }
                .frame(maxWidth: 400)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                // In the middle of the room under the bar; taller than it (large text), it scrolls.
                .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - topInset))
            }
            .scrollBounceBehavior(.basedOnSize)
            .pageTopMargin()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !wide {
                buttons
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .modifier(WelcomeIn(shown: shown, order: moves.count + 1, reduceMotion: reduceMotion))
            }
        }
        .onAppear { shown = true }
    }

    private var greeting: some View {
        VStack(spacing: 8) {
            Text(name.map { "Welcome, \($0)." } ?? "Welcome.")
                .type(Tokens.Typography.title, weight: .bold)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            // (two lines of their own: wrapped by width, the last words were left alone on a line)
            Text("Hyperanchor keeps your day calm:\none list, one clear next step.")
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink2)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    /// A move: its mark in a column of its own, the move in a word and how it is done under it.
    private func row(_ move: (mark: Mark, title: String, how: String)) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Group {
                switch move.mark {
                case .symbol(let name): Image(systemName: name).font(.icon(24))
                case .focus: FocusGlyph(size: 24)
                }
            }
            .foregroundStyle(.ink)
            .frame(width: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(move.title)
                    .type(Tokens.Typography.body, weight: .semibold)
                    .foregroundStyle(.ink)
                Text(move.how)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button("Try it with three examples", action: examples)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("welcome.examples")
            Button("Start with my own", action: own)
                .buttonStyle(SecondaryButtonStyle(fill: true))
                .accessibilityIdentifier("welcome.own")
        }
        .frame(maxWidth: 400)
    }
}

/// One piece of the welcome coming in: up from a little below as it clears, a beat after the one before (with Reduce
/// Motion, only clearing).
private struct WelcomeIn: ViewModifier {
    let shown: Bool
    let order: Int
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .animation(reduceMotion ? .easeOut(duration: Tokens.Motion.reduced)
                       : Motion.out(0.5).delay(0.06 + Double(order) * 0.055), value: shown)
    }
}
