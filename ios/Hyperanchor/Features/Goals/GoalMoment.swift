import SwiftUI

/// The moment a goal is reached (the web's `Moment.tsx` and `momentEngine.ts`). The page makes way, and the goal's card
/// comes off it to the middle of the screen (on the Roadmap, where there is none, it comes up by itself) and turns over,
/// once, in one long movement. On its other side, graphite, is the
/// same goal reached; as the card closes the number counts up to the steps it took and its weeks rise. It stands there,
/// still, and leans after a finger. Then it folds down into its square on the shelf, as the page comes back (or goes out
/// where it is). The card is all there is to see. A tap hurries it along.
///
/// One clock moves it, and nothing it does has a second start: each part of the way flows into the next.
@MainActor
@Observable
final class GoalMoment {
    /// The goal, as its card shows it, and as it does once it is reached.
    let id: String
    let front: GoalFaceModel
    let back: GoalFaceModel
    /// How much was done for it, in all; days, for a goal that was ticked every day.
    let steps: Int
    let daily: Bool
    /// Its card on the page, in the window (nil: it comes up in the middle); and how tall a card is at its full size.
    let from: CGRect?
    let tall: CGFloat
    let window: CGSize

    /// How the card stands: where its middle is in the window, how large it is, how far it has turned and leans back
    /// (degrees), and how much nearer than the page it is.
    struct Pose: Equatable {
        var x: CGFloat, y: CGFloat, size: CGFloat, turn = 0.0, tip = 0.0, near: CGFloat = 0
    }

    /// What there is to see.
    struct Look: Equatable {
        /// How much of the page is out of sight, and of the card there.
        var veil = 0.0, there = 1.0
        var pose: Pose
        /// The card's own size: smaller and smaller as it folds down into its square.
        var box: CGSize
        /// The number as it counts up, and how far the weeks have risen.
        var count = 0, risen = 0.0
    }

    private(set) var look: Look
    /// It leaves for its place: the page has the goal among those reached from here on.
    private(set) var leaves = false
    /// Its square on the shelf, as large as it will be there.
    private(set) var side: CGFloat

    /// The page makes room for the goal on the shelf, and says where (`land`); and all of it is over.
    @ObservationIgnored var onHome: () -> Void = {}
    @ObservationIgnored var onDone: () -> Void = {}

    // MARK: Times (seconds)

    /// The page makes way; the card comes to the middle; it turns.
    private static let dark = 0.44, rises = 1.0, turnsFor = 1.24
    /// Over onto its other side.
    private static let round = 180.0
    /// The number counts up and the weeks rise, from when the other side has come round so far.
    private static let tells = 100.0, counts = 0.86, weeks = 1.05
    /// The card stands there; and it goes home.
    private static let rests = 1.5, homes = 0.84, out = 0.5
    /// A tap right after the one that began it is that one's second half.
    private static let double = 0.45

    /// It sets off softly and arrives softly, across a little sooner than up or down, so its way is an arc.
    private static let across = SkyMath.bezier(0.32, 0, 0.18, 1), along = SkyMath.bezier(0.42, 0, 0.2, 1)
    /// It takes its time on its edge as well, and closes slowly.
    private static let turning = SkyMath.bezier(0.4, 0, 0.3, 1)
    private static let homing = SkyMath.bezier(0.42, 0, 0.18, 1), folding = SkyMath.bezier(0.46, 0, 0.22, 1)

    /// When it begins to turn (one that comes up by itself is seen first), when its other side begins to tell, when the card
    /// has closed, and when it has stood there long enough.
    private let turnsAt, tellsAt, shutAt: Double
    @ObservationIgnored private var stands: Double

    // MARK: The clock

    @ObservationIgnored private var clock: FrameClock?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var t = 0.0
    /// A tap hurries it along: the clock goes faster.
    @ObservationIgnored private var rate = 1.0
    @ObservationIgnored private var wanted = 1.0
    @ObservationIgnored private var lean = CGSize.zero
    @ObservationIgnored private var tilt = CGSize.zero
    @ObservationIgnored private var home: (at: Double, look: Look, to: CGRect?)?
    @ObservationIgnored private var shut = false

    init(id: String, front: GoalFaceModel, back: GoalFaceModel, steps: Int, daily: Bool, from: CGRect?, tall: CGFloat, side: CGFloat, window: CGSize) {
        self.id = id
        self.front = front
        self.back = back
        self.steps = steps
        self.daily = daily
        self.from = from
        self.tall = tall
        self.side = side
        self.window = window
        look = Look(there: from == nil ? 0 : 1, pose: Pose(x: from?.midX ?? window.width / 2, y: from?.midY ?? window.height / 2,
                                                           size: (from?.width ?? GoalCardSize.width) / GoalCardSize.width),
                    box: CGSize(width: GoalCardSize.width, height: tall))
        turnsAt = from == nil ? 0.24 : 0.06
        tellsAt = turnsAt + Self.when(Self.tells)
        shutAt = turnsAt + Self.when(174)
        stands = turnsAt + Self.turnsFor + Self.rests
    }

    func begin() {
        guard clock == nil else { return }
        Haptics.done()
        clock = FrameClock { [weak self] now in self?.frame(now) }
    }

    /// The finger over the card, from its middle to its edges (−1…1 each way): the card leans after it.
    func point(_ at: CGSize?) {
        lean = at ?? .zero
        if at != nil, !leaves { stands = max(stands, t + 1.1) }
    }

    /// Enough.
    func hurry() {
        guard !leaves, t > Self.double else { return }
        wanted = 2.6
        stands = min(stands, max(t, turnsAt + Self.turnsFor))
    }

    /// Where its square stands now (nil: there is none, and it goes out where it is).
    func land(at place: CGRect?) {
        guard home == nil else { return }
        if let place { side = place.width }
        home = (t, look, place)
    }

    private func end() {
        clock?.stop()
        clock = nil
        onDone()
    }

    private func frame(_ now: CFTimeInterval) {
        // (Everything that is shown is made in the first two.)
        frames += 1
        let apart = last.map { min(1 / 30, max(0, now - $0)) } ?? 0
        last = now
        guard frames > 2 else { return }
        rate += (wanted - rate) * (1 - exp(-apart * 9))
        t += apart * rate
        let soft = 1 - exp(-apart / 0.15)
        tilt.width += (lean.width - tilt.width) * soft
        tilt.height += (lean.height - tilt.height) * soft
        if home != nil { return goHome() }
        if t >= stands, !leaves {
            leaves = true
            wanted = 1
            onHome()
        }
        var next = look
        next.veil = SkyMath.smooth(0, Self.dark, t)
        if from == nil { next.there = SkyMath.smooth(0.04, 0.34, t) }
        next.pose = pose(t)
        next.count = Int((Double(steps) * (1 - pow(1 - Self.part(t, tellsAt, Self.counts), 2.2))).rounded())
        next.risen = Self.part(t, tellsAt, Self.weeks)
        // (Standing there it is still, and nothing is drawn.)
        if next != look { look = next }
        if !shut, t >= shutAt {
            shut = true
            Haptics.success()
        }
    }

    /// Where the card is, up to the time it leaves.
    private func pose(_ t: Double) -> Pose {
        let rise = min(1, t / Self.rises), x = Self.across(rise), y = Self.along(rise)
        let turned = Self.part(t, turnsAt, Self.turnsFor)
        // It leans after a finger once it has closed.
        let free = SkyMath.smooth(turnsAt + Self.turnsFor * 0.8, turnsAt + Self.turnsFor * 1.2, t)
        let middle = CGPoint(x: window.width / 2, y: window.height / 2 - 6)
        let start = from.map { ($0.midX, $0.midY, $0.width / GoalCardSize.width) } ?? (middle.x, middle.y + 34, 0.9)
        return Pose(
            x: start.0 + (middle.x - start.0) * x, y: start.1 + (middle.y - start.1) * y, size: start.2 + (1 - start.2) * y,
            turn: Self.round * Self.turning(turned) + Double(tilt.width) * 13 * free,
            // It leans back a little as it is lifted off the page.
            tip: 4 * sin(.pi * rise) - Double(tilt.height) * 10 * free,
            // It comes a little nearer as it turns, and goes back into its place.
            near: 44 * pow(sin(.pi * turned), 1.4)
        )
    }

    /// Home: the page comes back, and the card folds down into its square on the way there.
    private func goHome() {
        guard let home else { return }
        guard let to = home.to else { return goOut(home.look, t - home.at) }
        let u = t - home.at, was = home.look
        let k = Self.homing(min(1, u / Self.homes)), over = Self.homing(min(1, u / (Self.homes * 0.94)))
        let fold = Self.folding(min(1, u / Self.homes)), level = SkyMath.smooth(0, Self.homes * 0.5, u)
        func mix(_ a: CGFloat, _ b: CGFloat, _ k: Double) -> CGFloat { a + (b - a) * CGFloat(k) }
        var next = was
        next.veil = 1 - SkyMath.smooth(0.02, 0.56, u)
        next.pose = Pose(x: mix(was.pose.x, to.midX, over), y: mix(was.pose.y, to.midY, k), size: mix(was.pose.size, 1, k),
                         turn: was.pose.turn + (Self.round - was.pose.turn) * level, tip: was.pose.tip * (1 - level),
                         near: was.pose.near * CGFloat(1 - level))
        next.box = CGSize(width: mix(was.box.width, to.width, fold), height: mix(was.box.height, to.height, fold))
        next.count = steps
        next.risen = 1
        look = next
        guard u >= Self.homes else { return }
        Haptics.add()
        end()
    }

    /// It goes out where it is, up a little, and the page comes back.
    private func goOut(_ was: Look, _ u: Double) {
        let k = CGFloat(Self.along(min(1, u / Self.out)))
        var next = was
        next.veil = 1 - SkyMath.smooth(0.04, Self.out, u)
        next.there = 1 - SkyMath.smooth(0, Self.out * 0.8, u)
        next.pose.y = was.pose.y - 30 * k
        next.pose.size = was.pose.size * (1 - 0.06 * k)
        look = next
        if u >= Self.out { end() }
    }

    /// How much of `long` has gone by since `at` (0…1).
    private static func part(_ t: Double, _ at: Double, _ long: Double) -> Double { min(1, max(0, (t - at) / long)) }

    /// How long after it began to turn the card has turned this far.
    private static func when(_ turn: Double) -> Double {
        var low = 0.0, high = turnsFor
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if round * turning(middle / turnsFor) < turn { low = middle } else { high = middle }
        }
        return high
    }
}

extension GoalMoment {
    /// `goal` as it is, and as it will be: with everything done for it.
    convenience init(_ goal: Goal, steps: [TaskItem], today: DayKey, aiOffered: Bool, from: CGRect?, tall: CGFloat, side: CGFloat) {
        let progress = GoalMath.goalProgress(goal, steps: steps, today: today), run = Run.current(of: steps) ?? Run.finished(of: steps)
        let front = GoalFaceModel(goal: goal, progress: progress, today: today, aiOffered: aiOffered, won: false, run: run.map { RunFace($0, today: today) })
        var back = GoalFaceModel(goal: goal, progress: progress, today: today, aiOffered: false, won: true)
        back.reachedAt = TaskItem.timestamp()
        self.init(id: goal.id, front: front, back: back, steps: progress.total, daily: run != nil, from: from, tall: tall, side: side,
                  window: GoalMomentWindow.page?.bounds.size ?? .zero)
    }
}

/// Where it is shown: in front of everything while it lasts, a sheet too.
@MainActor
enum GoalMomentWindow {
    private static var front: UIWindow?

    /// The window the pages are in.
    static var page: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow
    }

    static func show(_ moment: GoalMoment, clock: TodayClock) {
        guard let page, let scene = page.windowScene else { return moment.onDone() }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.overrideUserInterfaceStyle = page.traitCollection.userInterfaceStyle
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: GoalMomentScene(moment: moment).environment(clock))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        // (Its card is there as the page's own goes.)
        window.layoutIfNeeded()
        front = window
    }

    static func hide() {
        front?.isHidden = true
        front?.rootViewController = nil
        front = nil
    }
}

// MARK: - How it is drawn

/// The card as a slab with two sides, seen from in front of the screen.
private struct Slab {
    let pose: GoalMoment.Pose
    let size: CGSize

    /// (From further away its far side is hardly smaller than the near one: it turns without looking bent.)
    static let eye: CGFloat = 2600, thick: CGFloat = 4

    /// From a side's own points to the window's. `over`: turned over; `depth`: so far in front of the slab's middle.
    func way(over: Bool = false, depth: CGFloat = 0) -> CATransform3D {
        var m = CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0)
        if over { m = CATransform3DConcat(m, CATransform3DMakeRotation(.pi, 0, 1, 0)) }
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(0, 0, depth))
        m = CATransform3DConcat(m, CATransform3DMakeScale(pose.size, pose.size, pose.size))
        m = CATransform3DConcat(m, CATransform3DMakeRotation(pose.turn * .pi / 180, 0, 1, 0))
        m = CATransform3DConcat(m, CATransform3DMakeRotation(pose.tip * .pi / 180, 1, 0, 0))
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(0, 0, pose.near))
        var eye = CATransform3DIdentity
        eye.m34 = -1 / Self.eye
        m = CATransform3DConcat(m, eye)
        return CATransform3DConcat(m, CATransform3DMakeTranslation(pose.x, pose.y, 0))
    }

    /// Its edge, all the way round.
    var edge: Path {
        let front = way(depth: Self.thick / 2), rear = way(depth: -Self.thick / 2)
        let r = Tokens.Radius.card, w = size.width, h = size.height
        // (Down the one side and up the other; the straight parts at the top and the foot are never seen from the edge.)
        var outline: [CGPoint] = []
        for (x, y, a) in [(w - r, r, -90.0), (w - r, h - r, 0), (r, h - r, 90), (r, r, 180)] {
            for i in 0...5 {
                let angle = (a + Double(i) * 18) * .pi / 180
                outline.append(CGPoint(x: x + r * CGFloat(cos(angle)), y: y + r * CGFloat(sin(angle))))
            }
        }
        func seen(_ p: CGPoint, _ m: CATransform3D) -> CGPoint {
            let deep = p.x * m.m14 + p.y * m.m24 + m.m44
            return CGPoint(x: (p.x * m.m11 + p.y * m.m21 + m.m41) / deep, y: (p.x * m.m12 + p.y * m.m22 + m.m42) / deep)
        }
        return Path { path in
            for i in outline.indices {
                let a = outline[i], b = outline[(i + 1) % outline.count]
                var corners = [seen(a, front), seen(b, front), seen(b, rear), seen(a, rear)]
                // (All of them the same way round: laid over each other they add up.)
                let area = (corners[2].x - corners[0].x) * (corners[3].y - corners[1].y) - (corners[3].x - corners[1].x) * (corners[2].y - corners[0].y)
                if area < 0 { corners.reverse() }
                path.addLines(corners)
                path.closeSubpath()
            }
        }
    }
}

private struct GoalMomentScene: View {
    let moment: GoalMoment
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let look = moment.look
        ZStack(alignment: .topLeading) {
            Color.surface.opacity(look.veil)
            card(look)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { touch in
                    guard hypot(touch.translation.width, touch.translation.height) > 6 else { return }
                    let wide = GoalCardSize.width / 2, tall = moment.tall / 2
                    moment.point(CGSize(width: min(1, max(-1, (touch.location.x - look.pose.x) / wide)),
                                        height: min(1, max(-1, (touch.location.y - look.pose.y) / tall))))
                }
                .onEnded { touch in
                    moment.point(nil)
                    if hypot(touch.translation.width, touch.translation.height) < 9 { moment.hurry() }
                }
        )
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear { moment.begin() }
    }

    /// The card, from the page to the shelf: its two sides and the edge between them. Both are there from the start, so
    /// nothing has to be made on the way.
    private func card(_ look: GoalMoment.Look) -> some View {
        let slab = Slab(pose: look.pose, size: look.box)
        // How far the side that is seen is turned from the eye (0: straight at it, 1: on its edge), and which it is.
        let turn = look.pose.turn * .pi / 180
        let faces = cos(turn) >= 0, away = 1 - abs(cos(turn))
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        return ZStack(alignment: .topLeading) {
            slab.edge
                .fill(Color(white: scheme == .dark ? 0.42 : 0.66))
                .opacity(away > 0.0002 ? 1 : 0)
            MomentFront(model: moment.front, tall: moment.tall)
                .equatable()
                .overlay { shape.fill(.black.opacity(away * (scheme == .dark ? 0.3 : 0.12))) }
                .projectionEffect(ProjectionTransform(slab.way(depth: Slab.thick / 2)))
                .opacity(faces ? 1 : 0)
            GoalFold(model: back, from: GoalSquare.Card(width: GoalCardSize.width, tall: moment.tall), side: moment.side,
                     count: look.count, risen: look.risen)
                .frame(width: look.box.width, height: look.box.height)
                .background { GoalMaterial() }
                .overlay { Color.black.opacity(away * 0.3) }
                .clipShape(shape)
                .projectionEffect(ProjectionTransform(slab.way(over: true, depth: -Slab.thick / 2)))
                .opacity(faces ? 0 : 1)
        }
        .compositingGroup()
        .opacity(look.there)
    }

    private var back: GoalFaceModel {
        var face = moment.back
        if moment.steps > 0 {
            face.big = .init(number: moment.steps, words: moment.daily ? trn(moment.steps, "day done", "days done") : trn(moment.steps, "step done", "steps done"))
        }
        return face
    }
}

/// The card as it stood on the page.
private struct MomentFront: View, Equatable {
    let model: GoalFaceModel
    let tall: CGFloat
    @State private var ringing = false

    nonisolated static func == (a: Self, b: Self) -> Bool { a.tall == b.tall }

    var body: some View {
        GoalCardShell(won: false, lifted: false) { GoalFace(model: rung, even: true, chevron: true) }
            .environment(\.goalCardHeight, tall)
            .onAppear { ringing = true }
    }

    /// Its ring has just been tapped.
    private var rung: GoalFaceModel {
        var face = model
        face.ringing = ringing
        return face
    }
}
