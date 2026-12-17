import SwiftUI
import UIKit

/// The map's moving, as iOS moves things: one finger drags it and lets it glide on (the scroll view's own momentum and
/// give at the ends), two pinch it closer or further around themselves, a tap opens what it lands on (off everything it
/// closes what is open), a double tap off everything comes closer, a two-finger tap goes further out, and a pointer
/// (iPad) shows what it is over. It is clear: the map is drawn under it, and this only moves the controller's view.
struct RoadmapScroller: UIViewRepresentable {
    let map: RoadmapController

    func makeUIView(context: Context) -> RoadmapScrollView {
        let view = RoadmapScrollView(map: map)
        view.show()
        return view
    }

    func updateUIView(_ view: RoadmapScrollView, context: Context) {}
}

/// The scroll view's content is as tall as the map can be moved at the zoom, and its offset is the moment at the map's
/// foot: `offset = (hi − t0) · z`, where `hi` is the latest the foot can be at (`hold` in geometry.ts).
final class RoadmapScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private weak var map: RoadmapController?
    /// The controller is moving the map: the offsets it sets are not the finger's.
    private var applying = false
    private let twice = UITapGestureRecognizer()

    init(map: RoadmapController) {
        self.map = map
        super.init(frame: .zero)
        backgroundColor = .clear
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = true
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        delaysContentTouches = false
        delegate = self
        // a second finger pinches; the map isn't dragged with two
        panGestureRecognizer.maximumNumberOfTouches = 1
        // VoiceOver moves the map with the map's own element
        isAccessibilityElement = false
        accessibilityElementsHidden = true

        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
        twice.addTarget(self, action: #selector(tappedTwice(_:)))
        twice.numberOfTapsRequired = 2
        // only off everything: a tap on a goal opens at once, without waiting to see if a second comes
        twice.delegate = self
        addGestureRecognizer(twice)
        let two = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwo(_:)))
        two.numberOfTouchesRequired = 2
        addGestureRecognizer(two)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
        map.scroller = self
    }

    required init?(coder: NSCoder) { nil }

    /// The controller's view, as the content's height and the offset.
    func show() {
        guard let map, let view = map.view, let range = map.range, map.size.height > 0 else { return }
        applying = true
        let height = (range.hi - range.lo) * view.z + map.size.height
        if abs(contentSize.height - height) > 0.5 || abs(contentSize.width - map.size.width) > 0.5 {
            contentSize = CGSize(width: map.size.width, height: height)
        }
        let y = (range.hi - view.t0) * view.z
        if abs(contentOffset.y - y) > 0.01 || contentOffset.x != 0 {
            if isDecelerating { setContentOffset(contentOffset, animated: false) }
            contentOffset = CGPoint(x: 0, y: y)
        }
        applying = false
    }

    /// A point of the gesture, on the map (the scroll view's bounds move with its offset).
    private func point(_ g: UIGestureRecognizer) -> CGPoint {
        let p = g.location(in: self)
        return CGPoint(x: p.x - bounds.minX, y: p.y - bounds.minY)
    }

    // MARK: Dragging

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !applying, let map, let view = map.view, let range = map.range, view.z > 0 else { return }
        map.scrolled(toT0: range.hi - contentOffset.y / view.z)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { map?.dragBegan() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { map?.dragEnded() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { map?.dragEnded() }

    // MARK: Pinching, tapping, pointing

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        guard let map else { return }
        switch g.state {
        case .began:
            setContentOffset(contentOffset, animated: false)
            // a drag the first finger began gives way to the two
            panGestureRecognizer.isEnabled = false
            panGestureRecognizer.isEnabled = true
            map.pinchBegan(atY: point(g).y)
        case .changed:
            if g.numberOfTouches >= 2 { map.pinched(g.scale, atY: point(g).y) }
        default:
            map.pinchEnded()
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) { map?.tap(at: point(g)) }

    @objc private func tappedTwice(_ g: UITapGestureRecognizer) { map?.zoomIn(at: point(g)) }

    @objc private func tappedWithTwo(_ g: UITapGestureRecognizer) { map?.zoomOut() }

    @objc private func hovered(_ g: UIHoverGestureRecognizer) {
        switch g.state {
        case .began, .changed: map?.pointer(at: point(g))
        default: map?.pointer(at: nil)
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard g === twice, let map else { return true }
        let p = touch.location(in: self)
        return map.pick(CGPoint(x: p.x - bounds.minX, y: p.y - bounds.minY), finger: true) == nil
    }
}
