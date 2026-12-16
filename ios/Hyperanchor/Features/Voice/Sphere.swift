import SwiftUI

/// The sphere on the voice screen (an iPhone's, and a window too short for the sky): the particle ring, a frame at a
/// time, in the color of the text: 60 frames a second while it moves to a voice or waits on the server (`lively`), 30
/// while it only drifts at rest. Decorative: VoiceOver hears what the screen is doing from its words instead.
struct Sphere: View {
    let ring: ParticleRing
    var lively = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / (lively ? 60 : 30))) { timeline in
            Canvas { context, size in
                ring.step(to: timeline.date)
                ring.draw(in: &context, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}
