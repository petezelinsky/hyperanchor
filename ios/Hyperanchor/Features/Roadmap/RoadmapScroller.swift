import SwiftUI
import UIKit

/// The map's moving, as iOS moves things: one finger drags it and lets it glide on (the scroll view's own momentum and
/// give at the ends), two pinch it closer or further around themselves, a tap opens what it lands on, a double tap off
/// the road comes closer, a two-finger tap goes further out, and a pointer (iPad) shows what it is over. It is clear:
/// the map is drawn under it, and this only moves the model's view.
struct RoadmapScroller: UIViewRepresentable {
    let model: RoadmapModel

    func makeUIView(context: Context) -> RoadmapScrollView {
        let view = RoadmapScrollView(model: model)
        view.show()
        return view
    }

    func updateUIView(_ view: RoadmapScrollView, context: Context) {}
}

/// The scroll view's content is as tall as the road can be moved at the zoom, and its offset is the view's moment:
/// `offset = (cy + (END − T0)) · z + 0.42 · height` (the web's `hold` keeps `cy` within 0.42 of a screen of either end).
final class RoadmapScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private weak var model: RoadmapModel?
    /// The model is moving the map: the offsets it sets are not the finger's.
    private var applying = false
    private let twice = UITapGestureRecognizer()

    init(model: RoadmapModel) {
        self.model = model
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
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        twice.addTarget(self, action: #selector(tappedTwice(_:)))
        twice.numberOfTapsRequired = 2
        // only off the road and the goals: a tap on them opens at once, without waiting to see if a second comes
        twice.delegate = self
        addGestureRecognizer(twice)
        let two = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwo(_:)))
        two.numberOfTouchesRequired = 2
        addGestureRecognizer(two)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
        model.scroller = self
    }

    required init?(coder: NSCoder) { nil }

    /// The model's view, as the content's height and the offset.
    func show() {
        guard let model, let view = model.view, let world = model.world, model.size.height > 0 else { return }
        let vh = model.size.height, span = Double(world.END - world.T0)
        applying = true
        let height = span * view.z + 0.84 * vh + vh
        if abs(contentSize.height - height) > 0.5 || abs(contentSize.width - model.size.width) > 0.5 {
            contentSize = CGSize(width: model.size.width, height: height)
        }
        let y = (view.cy + span) * view.z + 0.42 * vh
        if abs(contentOffset.y - y) > 0.01 || contentOffset.x != 0 { contentOffset = CGPoint(x: 0, y: y) }
        applying = false
    }

    /// Stops a glide where it is (the model is about to move the map itself).
    func halt() {
        guard isDecelerating || isDragging else { return }
        applying = true
        setContentOffset(contentOffset, animated: false)
        applying = false
    }

    /// A point of the gesture, on the map (the scroll view's bounds move with its offset).
    private func point(_ g: UIGestureRecognizer) -> CGPoint {
        let p = g.location(in: self)
        return CGPoint(x: p.x - bounds.minX, y: p.y - bounds.minY)
    }

    // MARK: Dragging

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !applying, let model, let view = model.view, let world = model.world, view.z > 0 else { return }
        model.scrolled(toCY: (contentOffset.y - 0.42 * model.size.height) / view.z - Double(world.END - world.T0))
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { model?.dragBegan() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { model?.dragEnded() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { model?.dragEnded() }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        model?.touchedDown()
    }

    // MARK: Pinching, tapping, pointing

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        guard let model else { return }
        switch g.state {
        case .began:
            halt()
            // a drag the first finger began gives way to the two
            panGestureRecognizer.isEnabled = false
            panGestureRecognizer.isEnabled = true
            model.pinchBegan(atY: point(g).y)
        case .changed:
            if g.numberOfTouches >= 2 { model.pinched(g.scale, atY: point(g).y) }
        default:
            model.pinchEnded()
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) { model?.tap(at: point(g)) }

    @objc private func tappedTwice(_ g: UITapGestureRecognizer) { model?.zoomIn(at: point(g)) }

    @objc private func tappedWithTwo(_ g: UITapGestureRecognizer) { model?.zoomOut() }

    @objc private func hovered(_ g: UIHoverGestureRecognizer) {
        switch g.state {
        case .began, .changed: model?.pointer(at: point(g))
        default: model?.pointer(at: nil)
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard g === twice, let model else { return true }
        let p = touch.location(in: self)
        return model.pick(at: CGPoint(x: p.x - bounds.minX, y: p.y - bounds.minY), finger: true) == nil
    }
}
