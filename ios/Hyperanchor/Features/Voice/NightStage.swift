import SwiftUI

/// Speak's night as the app has it: when it comes, what its sky does, when it gets light. `NightCore` draws it, on a thread of its own;
/// here is what the screen has to know meanwhile.
@MainActor
@Observable
final class NightStage {
    /// The wave of light has gone by the foot of the page: the buttons can come.
    private(set) var past = false
    /// It is still getting light.
    private(set) var lifts = false

    /// Where it is drawn, over the page or over Focus, and how everything stands there: known before it is needed.
    @ObservationIgnored private var views: [Bool: NightView] = [:]
    @ObservationIgnored private var rooms: [Bool: SpeakRoom] = [:]
    /// Where the finger was that ended it.
    @ObservationIgnored var pressed: CGPoint?
    @ObservationIgnored private var night: Night?
    @ObservationIgnored private var slow = false
    /// Each night has a number: what an earlier one still says changes nothing.
    @ObservationIgnored private var run = 0

    private var core: NightCore? { NightCore.shared }

    /// Made ready ahead of the first time.
    nonisolated static func prepare() async { _ = NightCore.shared }

    func stands(in view: NightView, focus: Bool) { views[focus] = view }

    /// How everything on the screen stands (large words, another window): the sky goes to its place.
    func stands(_ room: SpeakRoom, focus: Bool, now: Bool = false) {
        rooms[focus] = room
        guard now, var night else { return }
        night.window = room.window
        night.sky = room.middle
        night.skyRadius = room.sky / 2
        guard night != self.night else { return }
        self.night = night
        core?.place(night)
    }

    // MARK: Its course

    /// It comes out of Speak's sign (`sign`: its middle, `size`: the button's radius and how far the sign's dots are apart).
    func open(from sign: CGPoint?, size: (radius: CGFloat, dots: CGFloat), focus: Bool) {
        run += 1
        (past, lifts, pressed, night) = (false, false, nil, nil)
        guard let core, let view = views[focus], let room = rooms[focus], room.window.width > 0 else { return past = true }
        slow = UIAccessibility.isReduceMotionEnabled
        let lit = (view.traitCollection.userInterfaceStyle == .dark) != SpeakGround.isLight
        let from = sign ?? CGPoint(x: room.window.width - 41, y: room.window.height - room.insets - 76)
        let night = Night(from: from, dots: size.dots, lit: lit, sky: room.middle, skyRadius: room.sky / 2, window: room.window)
        self.night = night
        let mine = run
        core.open(night, foot: CGPoint(x: max(24, room.window.width / 2 - 130), y: room.window.height - room.buttons), slow: slow, on: view, tells: .init(
            clock: { [weak self] dark in if self?.run == mine { NightClock.isOver(dark: dark && !SpeakGround.isLight) } },
            foot: { [weak self] in if self?.run == mine { self?.past = true } },
            over: { [weak self, weak view] in
                guard let self, run == mine else { return }
                view?.rests()
                self.night = nil
                lifts = false
            }
        ))
    }

    /// What the sky does.
    func sky(_ mode: SkyMode, shown: Bool) { core?.sky(mode, shown: shown) }
    func flare(_ bright: Double) { core?.flare(bright) }
    func hear(_ source: (any HeardSource)?) { core?.hear(source) }
    func hear(speaking: Bool) { core?.hear(speaking: speaking) }

    /// The stars as they stand, and how it will get light: for those that go into the list.
    var stars: [SkyEngine.Dot] { night == nil ? [] : core?.stars ?? [] }
    var isLit: Bool { night?.lit ?? false }
    var dawn: Dawn? {
        guard let night else { return nil }
        return Dawn(from: pressed ?? CGPoint(x: night.window.width / 2, y: night.window.height - 94), window: night.window, lit: night.lit)
    }

    /// It gets light, from where it was pressed. `flight`: its stars go into the list meanwhile.
    func lift(flight: Flight?) {
        guard let dawn, !lifts else { return }
        lifts = true
        core?.lift(dawn, flight: flight)
    }
}

/// Where the night is drawn: over all of the window, with nothing in it until it comes.
struct NightSurface: UIViewRepresentable {
    let stage: NightStage
    let focus: Bool

    func makeUIView(context: Context) -> NightView {
        let view = NightView()
        stage.stands(in: view, focus: focus)
        return view
    }

    func updateUIView(_ view: NightView, context: Context) { stage.stands(in: view, focus: focus) }
}
