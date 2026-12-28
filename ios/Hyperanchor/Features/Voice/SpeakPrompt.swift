import SwiftUI

/// Speak before the first word: what to do here, and what comes of it. Two lines and nothing else; the first word that is said takes
/// their place.
struct SpeakPrompt: View {
    /// How much room there is for it.
    let room: CGFloat
    /// The night is still on its way.
    let waits: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        // (Where there is room for one line only, it is the first.)
        ViewThatFits(in: .vertical) {
            words(note: true)
            words(note: false)
        }
        .frame(maxHeight: room, alignment: .top)
        .onChange(of: waits, initial: true) { _, waits in if !waits { shown = true } }
        .accessibilityElement(children: .combine)
    }

    private func words(note: Bool) -> some View {
        VStack(spacing: 8) {
            Text(tr("Say your tasks out loud"))
                .font(.system(.title2, weight: .semibold))
                .kerning(-0.4)
                .foregroundStyle(.ink)
                .comes(shown, 0, reduceMotion)
            if note {
                Text(tr("Each one lands on its day."))
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink2)
                    .comes(shown, 1, reduceMotion)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private extension View {
    /// One after another, out of a soft blur into focus, like the words that will take their place.
    func comes(_ shown: Bool, _ order: Int, _ reduceMotion: Bool) -> some View {
        let far = !shown && !reduceMotion
        return opacity(shown ? 1 : 0)
            .blur(radius: far ? 5 : 0)
            .offset(y: far ? 6 : 0)
            .animation(Motion.choose(.timingCurve(0.3, 0.5, 0.2, 1, duration: 0.5).delay(0.09 * Double(order)), reduceMotion: reduceMotion), value: shown)
    }
}
