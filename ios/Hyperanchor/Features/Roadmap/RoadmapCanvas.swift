import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The map on the screen: a page that scrolls as iOS scrolls, with the roads filled by Core Animation and the words and
/// rings over them in SwiftUI. Two fingers come nearer round the place between them; a tap of two goes further off.
struct RoadmapCanvas: UIViewControllerRepresentable {
    let map: RoadmapMap
    @Environment(PageScroll.self) private var scroll: PageScroll?

    func makeUIViewController(context: Context) -> RoadmapCanvasController {
        RoadmapCanvasController(map: map)
    }

    func updateUIViewController(_ canvas: RoadmapCanvasController, context: Context) {
        canvas.bar = scroll
    }
}

final class RoadmapCanvasController: UIViewController, UIScrollViewDelegate {
    private let map: RoadmapMap
    private let scroll = UIScrollView()
    /// The page: the roads, and everything that stands on them.
    private let page = UIView()
    private let roads = RoadmapRoads()
    /// Over everything else on the road: what you pass goes under you.
    private let you = RoadmapYou()
    private let rows: UIHostingController<RoadmapRows>
    /// From the screen's left edge, as anywhere on iOS: back, from a goal's route to the whole map.
    private let back = UIScreenEdgePanGestureRecognizer()
    /// The app's bar on top: what goes under it fades.
    weak var bar: PageScroll?

    private var k = 1.0
    /// The page is being moved by the map: that isn't a finger.
    private var applying = false
    /// The page as it was, fading out over the one that is there now; and whether it has just been taken.
    private var ghost: UIView?
    private var taken = false

    init(map: RoadmapMap) {
        self.map = map
        rows = UIHostingController(rootView: RoadmapRows(scene: nil, map: map))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    /// The home indicator's room: the page goes on under it, and comes to rest over it.
    private var under: CGFloat { view.safeAreaInsets.bottom }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scroll.backgroundColor = .clear
        scroll.delegate = self
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.scrollsToTop = false
        scroll.contentInsetAdjustmentBehavior = .never
        // (A second finger pinches: the page isn't dragged with two.)
        scroll.panGestureRecognizer.maximumNumberOfTouches = 1
        view.addSubview(scroll)

        rows.sizingOptions = []
        rows.safeAreaRegions = []
        rows.view.backgroundColor = .clear
        addChild(rows)
        page.addSubview(roads)
        page.addSubview(rows.view)
        page.addSubview(you)
        scroll.addSubview(page)
        rows.didMove(toParent: self)

        let pinch = Pinch(target: self, action: #selector(pinched))
        // (With a second finger down, what the first one was about to press isn't meant.)
        pinch.both = { [weak self] in self?.rows.view.gestureRecognizers?.forEach { $0.letGo() } }
        scroll.addGestureRecognizer(pinch)
        let two = Tap(target: self, action: #selector(tappedWithTwo))
        two.numberOfTouchesRequired = 2
        scroll.addGestureRecognizer(two)
        back.edges = .left
        back.isEnabled = false
        back.addTarget(self, action: #selector(swipedBack))
        scroll.addGestureRecognizer(back)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if scroll.frame != view.bounds { scroll.frame = view.bounds }
        if map.canvas !== self { map.canvas = self }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        map.leaves()
    }

    // MARK: One frame

    /// Where the window begins on the page, in the map's points.
    var top: Double { Double(scroll.contentOffset.y) / k }

    /// Where the map's room ends on the screen, over the home indicator's.
    var foot: Double { Double(view.convert(CGPoint(x: 0, y: view.bounds.maxY - under), to: nil).y) }

    /// The page stops where it is, for the map to move it.
    func halt() {
        if scroll.isDecelerating { scroll.setContentOffset(scroll.contentOffset, animated: false) }
    }

    /// Everything of one frame in one go: the roads, the words, how high the page is and where it stands.
    func show(_ scene: RoadmapScene, top: Double?, foot: Double) {
        applying = true
        defer { applying = false }
        k = scene.k
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = CGSize(width: scene.F.W * k, height: scene.height * k)
        if scroll.contentSize != size {
            scroll.contentSize = size
            page.frame.size = size
            roads.frame.size = size
            you.frame.size = size
        }
        if back.isEnabled != map.route { back.isEnabled = map.route }
        let inset = foot * k + under
        if abs(scroll.contentInset.bottom - inset) > 0.1 { scroll.contentInset.bottom = inset }
        if let top, abs(scroll.contentOffset.y - top * k) > 0.01 { scroll.contentOffset = CGPoint(x: 0, y: top * k) }
        roads.show(scene.roads, k)
        you.show(scene.roads, k)
        rows.rootView = RoadmapRows(scene: scene, map: map)
        if rows.view.frame.size != size { rows.view.frame.size = size }
        rows.view.setNeedsLayout()
        rows.view.layoutIfNeeded()
        CATransaction.commit()
        bar?.moved(to: max(0, scroll.contentOffset.y))
    }

    /// What is on the screen now fades into what is drawn next, in place of going there.
    func dissolve() {
        // (All that changes in one go changes in one picture.)
        guard !taken, let ghost = scroll.snapshotView(afterScreenUpdates: false) else { return }
        taken = true
        DispatchQueue.main.async { [weak self] in self?.taken = false }
        self.ghost?.removeFromSuperview()
        self.ghost = ghost
        ghost.frame = scroll.frame
        ghost.isUserInteractionEnabled = false
        view.addSubview(ghost)
        scroll.alpha = 0
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            self.scroll.alpha = 1
            ghost.alpha = 0
        } completion: { _ in
            ghost.removeFromSuperview()
        }
    }

    // MARK: Fingers

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !applying else { return }
        bar?.moved(to: max(0, scroll.contentOffset.y))
        map.scrolled()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { map.caught() }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        let y = Double(g.location(in: view).y)
        switch g.state {
        case .began:
            halt()
            // (A drag the first finger began gives way to the two.)
            scroll.panGestureRecognizer.letGo()
            map.pinchBegan(at: y)
        case .changed:
            if g.numberOfTouches >= 2 { map.pinched(g.scale, at: y) }
        case .ended, .cancelled, .failed:
            map.pinchEnded(velocity: g.state == .ended ? g.velocity : 0, scale: g.scale)
        default: break
        }
    }

    @objc private func tappedWithTwo(_ g: UITapGestureRecognizer) { map.nudge(-1) }

    @objc private func swipedBack(_ g: UIScreenEdgePanGestureRecognizer) {
        // (With the finger still on its way: the road goes back by itself from there.)
        guard g.state == .changed || g.state == .ended, g.translation(in: view).x > 24 else { return }
        g.letGo()
        map.close()
    }

    /// Two fingers count whatever the first of them has begun by then: a drag of the page, or a press on something of the map
    /// (SwiftUI's own gestures would keep these two from ever beginning).
    private final class Pinch: UIPinchGestureRecognizer {
        /// The second finger is down.
        var both: () -> Void = {}
        /// Where the two of them were by then.
        private var start: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            guard numberOfTouches == 2 else { return }
            start = location(in: view)
            both()
        }

        /// Two fingers going the same way take the road along, as near as it is: no pinch, but no press either.
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesMoved(touches, with: event)
            guard state == .possible, numberOfTouches == 2, let start else { return }
            let now = location(in: view)
            if hypot(now.x - start.x, now.y - start.y) > 10 { state = .began }
        }

        override func reset() {
            super.reset()
            start = nil
        }

        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }

    private final class Tap: UITapGestureRecognizer {
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { other is Pinch }
    }
}

private extension UIGestureRecognizer {
    /// What it has begun ends here, and nothing comes of it.
    func letGo() {
        guard isEnabled else { return }
        isEnabled = false
        isEnabled = true
    }
}

// MARK: - The roads

/// The roads of the map, flat shapes filled by Core Animation: sharp at every size, and only what is in the window costs
/// anything, however long the way is.
final class RoadmapRoads: UIView {
    private let behind = Stack(), gray = Stack()
    private let edges = CALayer(), inks = CALayer()
    private var ways: [RoadmapDrawing.Way: (edge: Stack, ink: Stack)] = [:]
    private let week = CAShapeLayer()
    private var won: [(disc: CAShapeLayer, tick: CAShapeLayer)] = []
    private let wons = CALayer()
    private let marks = CAShapeLayer(), ripple = CAShapeLayer()
    private var last: (drawing: RoadmapDrawing, k: Double)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for one in [marks, behind, gray, edges, inks, week, wons, ripple] { layer.addSublayer(one) }
        marks.lineCap = .round
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (view: RoadmapRoads, _) in
            if let last = view.last { view.show(last.drawing, last.k) }
        }
    }

    required init?(coder: NSCoder) { nil }

    /// The colors of the theme it is drawn in.
    struct Paint {
        let road, edge, done, ink, page: CGColor

        init(_ traits: UITraitCollection) {
            func color(_ c: UIColor) -> CGColor { c.resolvedColor(with: traits).cgColor }
            road = color(Made.road)
            edge = color(Made.roadEdge)
            done = color(Made.roadDone)
            ink = color(Made.ink)
            page = color(Made.page)
        }

        func of(_ tone: RoadmapRoad.Tone) -> CGColor {
            switch tone {
            case .road: road
            case .edge: edge
            case .ink: ink
            case .page: page
            }
        }
    }

    private enum Made {
        static let road = Tokens.road.uiColor
        static let roadEdge = Tokens.roadEdge.uiColor
        static let roadDone = Tokens.roadDone.uiColor
        static let ink = Tokens.ink.uiColor
        static let page = Tokens.surface.uiColor
    }

    func show(_ d: RoadmapDrawing, _ k: Double) {
        last = (d, k)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let paint = Paint(traitCollection), m = CGAffineTransform(scaleX: k, y: k)
        behind.show(d.behind, m, paint)
        gray.show(d.gray, m, paint)

        // (Each way's edges, then each one's ink: where two cross, neither cuts the other.)
        for (key, way) in ways where !d.inks.contains(where: { $0.key == key }) {
            for one in [way.edge, way.ink] { one.removeFromSuperlayer() }
            ways[key] = nil
        }
        for way in d.inks {
            let stacks = ways[way.key] ?? {
                let made = (edge: Stack(), ink: Stack())
                edges.addSublayer(made.edge)
                inks.addSublayer(made.ink)
                ways[way.key] = made
                return made
            }()
            for (stack, shapes) in [(stacks.edge, way.edge), (stacks.ink, way.ink)] {
                stack.opacity = Float(way.o)
                stack.position = CGPoint(x: way.over * k, y: way.down * k)
                stack.show(shapes, m, paint)
            }
        }

        week.isHidden = d.week == nil
        if let dot = d.week {
            week.path = CGPath(ellipseIn: CGRect(x: dot.at.x - dot.r, y: dot.at.y - dot.r, width: dot.r * 2, height: dot.r * 2), transform: [m])
            week.fillColor = paint.ink
        }

        while won.count < d.won.count {
            let one = (disc: CAShapeLayer(), tick: CAShapeLayer())
            one.disc.path = CGPath(ellipseIn: CGRect(x: -9, y: -9, width: 18, height: 18), transform: nil)
            let tick = CGMutablePath()
            tick.addLines(between: [CGPoint(x: -3.9, y: 0.3), CGPoint(x: -1.3, y: 2.9), CGPoint(x: 3.9, y: -2.7)])
            one.tick.path = tick
            one.tick.fillColor = nil
            one.tick.lineWidth = 1.7
            one.tick.lineCap = .round
            one.tick.lineJoin = .round
            one.disc.addSublayer(one.tick)
            wons.addSublayer(one.disc)
            won.append(one)
        }
        for (i, one) in won.enumerated() {
            one.disc.isHidden = i >= d.won.count
            guard i < d.won.count else { continue }
            let x = d.won[i], scale = d.wonSize / 9 * k
            one.disc.position = CGPoint(x: x.at.x * k, y: x.at.y * k)
            one.disc.transform = CATransform3DMakeScale(scale, scale, 1)
            one.disc.contentsScale = traitCollection.displayScale
            one.disc.opacity = Float(x.o)
            one.disc.fillColor = x.open ? paint.ink : paint.done
            one.tick.strokeColor = paint.page
        }

        marks.isHidden = d.marks.isEmpty
        if !d.marks.isEmpty {
            let path = CGMutablePath()
            // (They come out of the road, and go back into it.)
            for one in d.marks where one.o > 0.05 {
                path.move(to: CGPoint(x: one.at.x - 7 * one.o, y: one.at.y), transform: m)
                path.addLine(to: one.at, transform: m)
            }
            marks.path = path
            marks.strokeColor = paint.done
            marks.lineWidth = 1.5 * k
        }

        ripple.isHidden = d.ripple == nil
        if let one = d.ripple {
            ripple.path = CGPath(ellipseIn: CGRect(x: one.at.x - one.r, y: one.at.y - one.r, width: one.r * 2, height: one.r * 2), transform: [m])
            ripple.fillColor = paint.ink
            ripple.opacity = Float(one.o)
        }
    }

    /// Shapes one over another, each filled with its tone.
    private final class Stack: CALayer {
        private var shapes: [CAShapeLayer] = []

        func show(_ list: [RoadmapRoad.Shape], _ m: CGAffineTransform, _ paint: Paint) {
            while shapes.count < list.count {
                let one = CAShapeLayer()
                addSublayer(one)
                shapes.append(one)
            }
            for (i, one) in shapes.enumerated() {
                guard i < list.count else {
                    one.isHidden = true
                    one.path = nil
                    continue
                }
                one.isHidden = false
                one.path = list[i].path(m)
                one.fillColor = paint.of(list[i].tone)
                one.opacity = Float(list[i].o)
            }
        }
    }
}

/// You: a navigator's arrow on a disc.
final class RoadmapYou: UIView {
    private let disc = CAShapeLayer(), arrow = CAShapeLayer()
    private var last: (drawing: RoadmapDrawing, k: Double)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for one in [disc, arrow] { layer.addSublayer(one) }
        arrow.lineJoin = .round
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (view: RoadmapYou, _) in
            if let last = view.last { view.show(last.drawing, last.k) }
        }
    }

    required init?(coder: NSCoder) { nil }

    func show(_ d: RoadmapDrawing, _ k: Double) {
        last = (d, k)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let paint = RoadmapRoads.Paint(traitCollection), r = d.ring * k, s = r / 22
        disc.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
        disc.position = CGPoint(x: d.you.x * k, y: (d.you.y + d.lift) * k)
        disc.fillColor = paint.ink
        disc.transform = CATransform3DMakeScale(d.size, d.size, 1)
        arrow.path = RoadmapArrow.path(s)
        arrow.position = disc.position
        arrow.fillColor = paint.page
        arrow.strokeColor = paint.page
        arrow.lineWidth = 2.2 * s
        arrow.transform = CATransform3DRotate(disc.transform, d.lean, 0, 0, 1)
    }
}

extension RoadmapRoad.Shape {
    /// The outlines as one path, `m` of the map's points to the screen's.
    func path(_ m: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        for one in outlines {
            switch one {
            case .dot(let p, let r):
                path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2), transform: m)
            case .ribbon(let line, let left, let right, let start, let end):
                guard let first = line.first, let last = line.last, let l = left.last, let r = right.first else { continue }
                // Up its left side, round its end, back down its right side and round its start.
                path.addLines(between: left, transform: m)
                path.addRelativeArc(center: last, radius: end, startAngle: atan2(l.y - last.y, l.x - last.x), delta: .pi, transform: m)
                for p in right.reversed() { path.addLine(to: p, transform: m) }
                path.addRelativeArc(center: first, radius: start, startAngle: atan2(r.y - first.y, r.x - first.x), delta: .pi, transform: m)
                path.closeSubpath()
            }
        }
        return path
    }
}
