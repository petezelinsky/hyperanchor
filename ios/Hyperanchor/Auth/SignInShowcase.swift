import SwiftUI

/// The sign-in screen's showcase, the web's (src/components/landing/Showcase.tsx): scenes from the app's pages, one at a
/// time on the app's canvas, moving on by itself: the pictures alone, no words under them (the caption is
/// VoiceOver's). Here: Speak, a size on every task and the week in
/// Analytics (the web's fourth, the Roadmap, isn't in the app). Each scene is drawn from its own clock `t` (ms since it
/// began, SignInScenes.swift), so it can start over, or stand finished with Reduce Motion, where it only changes when a
/// dot is tapped. It plays only while the screen is in front.
struct SignInShowcase: View {
    /// Off while the launch screen hands over: the first scene waits at its start.
    var playing: Bool
    /// iPad: the scenes may grow with the panel, up to 1.4 times, and stand taller, as the web's do on a big screen.
    var grow = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = Clock()

    /// The slide on show, the moment in it, and which showing of it this is (a scene starts afresh each time).
    struct Clock: Equatable {
        var slide = 0
        var t = 0
        var run = 0
    }

    private static let slides = ShowcaseSlide.allCases

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                let slide = Self.slides[clock.slide]
                SlideView(slide: slide, t: clock.t, grow: grow)
                    .id(clock.run)
                    .transition(.slideLeave)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            dots
                .padding(.top, 14)
                .padding(.bottom, 14)
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.canvas, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What Hyperanchor does")
        .onChange(of: reduceMotion, initial: true) { _, reduced in
            clock.t = reduced ? Self.slides[clock.slide].still : 0
        }
        .task(id: running) {
            guard running else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(ShowcaseSlide.step))
                guard !Task.isCancelled else { return }
                tick()
            }
        }
    }

    private var running: Bool { playing && !reduceMotion && scenePhase == .active }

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

    /// Without autoplay (Reduce Motion) a picked scene is shown finished.
    private func pick(_ i: Int) {
        guard i != clock.slide else { return }
        withAnimation(.timingCurve(0.4, 0, 1, 1, duration: 0.26)) {
            clock = Clock(slide: i, t: reduceMotion ? Self.slides[i].still : 0, run: clock.run + 1)
        }
    }

    /// A dot a scene; the one on show is longer and fills as its scene plays.
    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(Self.slides.indices, id: \.self) { i in
                let on = i == clock.slide
                Button { pick(i) } label: {
                    Capsule()
                        .fill(.ink3)
                        .frame(width: on ? 28 : 6, height: 6)
                        .overlay(alignment: .leading) {
                            if on {
                                GeometryReader { geo in
                                    Capsule()
                                        .fill(.ink)
                                        .frame(width: geo.size.width * (reduceMotion ? 1 : min(1, Double(clock.t) / Double(Self.slides[i].finished))))
                                        .animation(.linear(duration: 0.05), value: clock.t)
                                }
                            }
                        }
                        .clipShape(Capsule())
                        .frame(height: 24)
                        .padding(.horizontal, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show slide \(i + 1) of \(Self.slides.count): \(Self.slides[i].name)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.25), value: clock.slide)
    }
}

/// The showcase's slides, the web's `SLIDES` without the Roadmap: the scene, its name for the dots, its caption (for VoiceOver), and
/// how long it plays (ms).
enum ShowcaseSlide: Int, CaseIterable {
    case speak, sizes, week

    /// The clock ticks in steps this long (ms).
    static let step = 50
    /// A button in a scene stays pressed this long (ms).
    static let press = 250

    var name: String { ["Speak", "Task sizes", "Analytics"][rawValue] }
    var title: String { ["Say your day out loud", "A size on every task", "See how the week went"][rawValue] }
    var text: String {
        [
            "Speak for a minute. Your words become tasks, each one on its own day.",
            "Claude reads a new task and guesses how long it will take. One tap changes it.",
            "What got done, how much effort it took, and a short summary written by Claude.",
        ][rawValue]
    }

    var end: Int { [SpeakTimes.end, SizesTimes.end, WeekTimes.end][rawValue] }
    /// The scene's last moment: how it stands finished.
    var finished: Int { end - Self.step }
    /// The moment it stands at with Reduce Motion: its last, or for Speak the sheet with the tasks found (its last
    /// moment is an almost empty screen).
    var still: Int { self == .speak ? SpeakTimes.add - Self.step : finished }
}

/// A slide: its scene, as large as the room allows (the scenes are laid out at the web's size and scaled to fit, never
/// past it on a phone). It comes in as the app's summary does, rising a little into focus; it leaves upward. Its
/// caption is VoiceOver's alone.
private struct SlideView: View {
    let slide: ShowcaseSlide
    let t: Int
    let grow: Bool

    /// A scene's screen: 440 wide at most, as tall as the app's screen piece it shows.
    static let box = CGSize(width: 440, height: SceneScreen.height)

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let room = geo.size
                // iPad: up to 1.4 times, the screen as tall as the panel allows, so the scene fills it as the app fills
                // the screen. A phone: as wide as the room (never past 1), the screen shorter where the room is (down to
                // `SceneScreen.shortest`), so a small iPhone keeps the scene large rather than shrinking it whole.
                let k = grow
                    ? min(1.4, room.height / Self.box.height, room.width / 320)
                    : min(1, room.width / 360, room.height / SceneScreen.shortest)
                let width = min(grow ? Self.box.width : 400, room.width / max(k, 0.01))
                let height = grow
                    ? min(SceneScreen.tallest, max(Self.box.height, room.height / max(k, 0.01)))
                    : min(Self.box.height, room.height / max(k, 0.01))
                scene(width: width, height: height)
                    .frame(width: width, height: height)
                    .scaleEffect(k)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .slideIn(delay: 0.1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(slide.title). \(slide.text)")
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
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .onAppear {
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.62).delay(delay)) { shown = true }
                }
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
    /// A slide's parts come in by themselves (`slideIn`); the slide leaves upward, out of focus.
    static var slideLeave: AnyTransition {
        .asymmetric(insertion: .identity, removal: .modifier(active: Leave(gone: true), identity: Leave(gone: false)))
    }
}
