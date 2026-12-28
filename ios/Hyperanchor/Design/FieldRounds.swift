import SwiftUI

// Beside the field at iPhone's foot stands one round button of glass, as high as it: Speak; and over it, once there
// are words, the arrow that sends them.

enum FieldRound {
    /// Between the field and the button.
    static let gap: CGFloat = 10
    /// From the field's edge to what is written in it.
    static let words: CGFloat = 20
}

/// The arrow that sends what is written: a disc of ink that grows over Speak with the first letter and shrinks away again when
/// the field empties, as on Tasks (`ComposerBar`). While something is being done with the words sent, it stops that.
struct SendDisc: View {
    let size: CGFloat
    let ready: Bool
    /// What it does, for VoiceOver, and its name for the tests.
    let label: String
    let identifier: String
    var stop: (() -> Void)?
    let send: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let stops = stop != nil, shows = ready || stops
        Button {
            if let stop { stop() } else { send() }
        } label: {
            ZStack {
                Image(systemName: "arrow.up")
                    .font(.system(size: (size * 0.36).rounded(), weight: .semibold))
                    .opacity(stops ? 0 : 1)
                    .scaleEffect(!stops || reduceMotion ? 1 : 0.7)
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .frame(width: (size * 0.3).rounded(), height: (size * 0.3).rounded())
                    .opacity(stops ? 1 : 0)
                    .scaleEffect(stops || reduceMotion ? 1 : 0.7)
            }
            .foregroundStyle(.onPrimary)
            .frame(width: size, height: size)
            .background(.primaryFill, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .scaleEffect(shows || reduceMotion ? 1 : 0.01)
        .opacity(shows || !reduceMotion ? 1 : 0)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: stops ? 2 : shows ? 1 : 0)
        .allowsHitTesting(shows)
        .accessibilityLabel(stops ? tr("Stop") : label)
        .accessibilityShowsLargeContentViewer { Label(stops ? tr("Stop") : label, systemImage: stops ? "stop.fill" : "arrow.up") }
        .accessibilityIdentifier(stops ? "agent.stop" : identifier)
        .accessibilityHidden(!shows)
    }
}
