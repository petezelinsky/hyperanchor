import SwiftUI

/// The sign-in screen's illustration: three small stories the web's showcase also tells (src/components/landing/Showcase.tsx)
/// — Speak, a size on every task, the week in Analytics; the web's fourth, the Roadmap, isn't in the app — told with
/// the app's own pieces (SignInScenes.swift) on the screen's own color. It is a picture: nothing in it can be tapped or
/// looks as if it could (no buttons, no dots to pick a story), and it moves on by itself, a story after another, while
/// the screen is in front. VoiceOver reads it as one image, the three stories in words. With Reduce Motion each story
/// stands finished and gives way to the next by fading.
struct SignInShowcase: View {
    /// Off while the launch screen hands over: the first story waits at its start.
    var playing: Bool
    /// iPad: the stories may grow with the room, up to 1.4 times, and stand taller.
    var grow = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = Clock()

    /// The story on show, the moment in it, and which showing of it this is (a story starts afresh each time).
    struct Clock: Equatable {
        var slide = 0
        var t = 0
        var run = 0
    }

    private static let slides = ShowcaseSlide.allCases
    /// With Reduce Motion a finished story stays this long (s).
    private static let still = 6.0

    var body: some View {
        ZStack {
            SlideView(slide: Self.slides[clock.slide], t: clock.t, grow: grow)
                .id(clock.run)
                .transition(reduceMotion ? .opacity : .slideLeave)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Self.slides.map { "\($0.title). \($0.text)" }.joined(separator: " "))
        .onChange(of: reduceMotion, initial: true) { was, reduced in
            guard was != reduced || reduced else { return }
            let slide = Self.slides[clock.slide]
            clock = Clock(slide: clock.slide, t: reduced ? slide.finished : 0, run: clock.run + (was != reduced ? 1 : 0))
        }
        .task(id: running) {
            guard running > 0 else { return }
            while !Task.isCancelled {
                if running == 2 {
                    try? await Task.sleep(for: .seconds(Self.still))
                    guard !Task.isCancelled else { return }
                    let next = (clock.slide + 1) % Self.slides.count
                    withAnimation(.easeInOut(duration: 0.6)) {
                        clock = Clock(slide: next, t: Self.slides[next].finished, run: clock.run + 1)
                    }
                } else {
                    try? await Task.sleep(for: .milliseconds(ShowcaseSlide.step))
                    guard !Task.isCancelled else { return }
                    tick()
                }
            }
        }
    }

    /// 0: standing still (not shown yet, or the app is behind another); 1: playing; 2: Reduce Motion, a finished
    /// story at a time.
    private var running: Int {
        guard playing, scenePhase == .active else { return 0 }
        return reduceMotion ? 2 : 1
    }

    private func tick() {
        let t = clock.t + ShowcaseSlide.step
        if t < Self.slides[clock.slide].end {
            clock.t = t
        } else {
            withAnimation(.timingCurve(0.4, 0, 1, 1, duration: 0.26)) {
                clock = Clock(slide: (clock.slide + 1) % Self.slides.count, t: 0, run: clock.run + 1)
            }
        }
    }
}

/// The illustration's stories, the web's `SLIDES` without the Roadmap: what each shows, in words (for VoiceOver), and
/// how long it plays (ms).
enum ShowcaseSlide: Int, CaseIterable {
    case speak, sizes, week

    /// The clock ticks in steps this long (ms).
    static let step = 50

    var title: String { [tr("Say your day out loud"), tr("A size on every task"), tr("See how the week went")][rawValue] }
    var text: String {
        [
            tr("Speak for a minute. Your words become tasks, each one on its own day."),
            tr("AI reads a new task and guesses how long it will take. One tap changes it."),
            tr("What got done, how much effort it took, and a short AI summary."),
        ][rawValue]
    }

    var end: Int { [SpeakTimes.end, SizesTimes.end, WeekTimes.end][rawValue] }
    /// The story's last moment: how it stands finished.
    var finished: Int { end - Self.step }
}

/// A story, as large as the room allows: laid out in a room `SceneRoom.width` wide at most and as tall as the room it
/// has, then scaled to fit (never past `phone` on a phone; on iPad up to 1.4 times). It comes in rising a little into focus,
/// as the app's summary does; it leaves upward.
private struct SlideView: View {
    let slide: ShowcaseSlide
    let t: Int
    let grow: Bool

    /// The picture's scale on a phone, at most.
    static let phone: CGFloat = 0.9

    var body: some View {
        GeometryReader { geo in
            let room = geo.size
            // A phone: a little smaller than the app itself (0.9), so it reads as a picture of it, not as the screen
            // to use; narrower than the buttons under it on every iPhone. Shorter where the room is (down to
            // `SceneRoom.shortest`), so a small iPhone keeps the story as large rather than shrinking it whole.
            // iPad: up to 1.4 times.
            let k = grow
                ? min(1.4, room.height / SceneRoom.height, room.width / 320)
                : min(Self.phone, room.width / 360, room.height / SceneRoom.shortest)
            let width = min(grow ? SceneRoom.wide : SceneRoom.width, room.width / max(k, 0.01))
            let height = min(SceneRoom.tallest, room.height / max(k, 0.01))
            scene(width: width, height: height)
                .frame(width: width, height: height)
                .scaleEffect(k)
                .frame(width: room.width, height: room.height)
        }
        .slideIn(delay: 0.1)
    }

    @ViewBuilder
    private func scene(width: CGFloat, height: CGFloat) -> some View {
        switch slide {
        case .speak: SpeakScene(t: t, width: width, height: height)
        case .sizes: SizesScene(t: t, width: width, height: height)
        case .week: WeekScene(t: t, width: width, height: height)
        }
    }
}

// MARK: - Coming and going

private struct SlideIn: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.62).delay(delay)) { shown = true }
            }
    }
}

private struct Leave: ViewModifier {
    let gone: Bool

    func body(content: Content) -> some View {
        content
            .opacity(gone ? 0 : 1)
            .offset(y: gone ? -8 : 0)
            .blur(radius: gone ? 6 : 0)
    }
}

private extension View {
    func slideIn(delay: Double) -> some View { modifier(SlideIn(delay: delay)) }
}

private extension AnyTransition {
    /// A story comes in by itself (`slideIn`); it leaves upward, out of focus.
    static var slideLeave: AnyTransition {
        .asymmetric(insertion: .identity, removal: .modifier(active: Leave(gone: true), identity: Leave(gone: false)))
    }
}
