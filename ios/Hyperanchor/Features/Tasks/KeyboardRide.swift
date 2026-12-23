import SwiftUI
import UIKit

/// The card a person writes in stays whole above the keyboard: its list moves up with the keyboard, as if the keyboard's
/// edge pushed the card. Left to itself a List lets the keyboard lie over the field, scrolls only then, and no further
/// than the line being typed: a task's notes stayed under the keyboard. One for the app: it moves whichever list the
/// field stands in, and leaves alone a field that stands in none (the bar at the bottom, a sheet's).
@MainActor
final class KeyboardRide: NSObject {
    static let shared = KeyboardRide()

    /// Between a row and the keyboard (a card keeps half of `TaskCard.gap` more inside its row).
    private static let gap: CGFloat = 5
    /// Under the line being typed, in a card too tall to be seen whole.
    private static let below: CGFloat = 24

    /// Unseen. The system moves it exactly as it moves the keyboard, so where it is drawn now is the keyboard's top now.
    private let edge = UIView()
    /// Where it set out from, until the system has drawn it on its way.
    private var from: CGFloat = 0
    private weak var field: UIView?
    /// The keyboard is up, docked at the bottom, and its top is here in the field's window.
    private var top: CGFloat?
    private var link: CADisplayLink?
    private var end: CFTimeInterval = 0
    /// The keyboard goes until then.
    private var gone: CFTimeInterval = 0

    /// The keyboard is on its way out, and the list it had pushed up comes back with it: the system moves both, in the
    /// movement of the keyboard. What only follows the list (the bar's second row) hears of its new place at once, and
    /// goes there in the same movement.
    var leaving: Animation? { CACurrentMediaTime() < gone ? .spring(duration: 0.25, bounce: 0) : nil }

    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(moves(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            center.addObserver(self, selector: #selector(begins(_:)), name: name, object: nil)
        }
    }

    /// The keyboard comes up, goes, or takes another height.
    @objc private func moves(_ note: Notification) {
        guard let info = note.userInfo,
              let to = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double,
              let curve = info[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt else { return }
        if top != nil, to.minY >= UIScreen.main.bounds.maxY - 1 {
            gone = CACurrentMediaTime() + duration
            top = nil
        }
        guard let writing = UIResponder.current as? UIView, writing is UITextInput, let window = writing.window else { return top = nil }
        let place = window.convert(to, from: window.screen.coordinateSpace)
        // A keyboard floating over an iPad's page covers what it covers; one that leaves pushes nothing.
        guard place.minY < window.bounds.maxY - 1, place.width >= window.bounds.width - 1 else { return top = nil }
        // From where it stands, or from under the screen (the system's own word on that is often no place at all).
        let from = top ?? window.bounds.maxY
        top = place.minY
        field = writing
        ride(from: from, to: place.minY, in: window, duration: duration, options: UIView.AnimationOptions(rawValue: curve << 16))
    }

    /// Another field is written in with the keyboard already up: the list goes over to its card.
    @objc private func begins(_ note: Notification) {
        guard let top, let writing = note.object as? UIView, let window = writing.window, let (row, list) = place(of: writing) else { return }
        field = writing
        let now = list.convert(CGPoint(x: 0, y: row.frame.maxY + Self.gap), to: window).y
        guard now > top else { return }
        ride(from: now, to: top, in: window, duration: Tokens.Motion.base, options: .curveEaseOut)
    }

    /// The card grew under the words typed into it (a second line of a title, a note's next line).
    func grew(_ row: UIView, to height: CGFloat) {
        guard top != nil, link == nil, let field, field.isFirstResponder, field.isDescendant(of: row) else { return }
        keepUp(rowHeight: height)
    }

    // MARK: Moving

    private func ride(from: CGFloat, to: CGFloat, in window: UIWindow, duration: Double, options: UIView.AnimationOptions) {
        if edge.superview !== window {
            edge.isUserInteractionEnabled = false
            edge.alpha = 0
            window.insertSubview(edge, at: 0)
        }
        // The keyboard says twice where it is going when its suggestions join in on the way: the edge only turns there.
        if link == nil {
            self.from = from
            UIView.performWithoutAnimation { edge.center = CGPoint(x: 0, y: from) }
        }
        UIView.animate(withDuration: duration, delay: 0, options: [options, .beginFromCurrentState]) { self.edge.center.y = to }
        // A little longer than the keyboard: the card may still be growing by the line for its notes.
        end = CACurrentMediaTime() + duration + 0.2
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        keepUp()
        if CACurrentMediaTime() > end || field?.isFirstResponder != true { stop() }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    private func keepUp(rowHeight: CGFloat? = nil) {
        guard let field, let window = field.window, let (row, list) = place(of: field) else { return stop() }
        // The finger has the list now.
        guard !list.isTracking else { return stop() }
        let keyboard = list.convert(CGPoint(x: 0, y: edgeNow), from: window).y
        let height = rowHeight ?? row.frame.height
        var bottom = row.frame.minY + height + Self.gap
        if height + Self.gap > keyboard - list.contentOffset.y - list.adjustedContentInset.top {
            bottom = min(bottom, lineEnd(of: field, in: list) + Self.below)
        }
        if bottom > keyboard { list.contentOffset.y += bottom - keyboard }
    }

    /// The keyboard's top as it is drawn. A layer that hasn't been drawn yet since it was set on its way has no place, or
    /// an old one.
    private var edgeNow: CGFloat {
        let to = edge.center.y
        guard let now = edge.layer.presentation()?.position.y, now >= min(from, to) - 1, now <= max(from, to) + 1 else { return from }
        return now
    }

    /// Where the line being typed ends, in the list.
    private func lineEnd(of field: UIView, in list: UIView) -> CGFloat {
        guard let words = field as? UITextInput, let range = words.selectedTextRange else { return field.convert(field.bounds, to: list).maxY }
        return field.convert(words.caretRect(for: range.end), to: list).maxY
    }

    private func place(of field: UIView) -> (row: UIView, list: UICollectionView)? {
        var above = field.superview
        while let one = above, !(one is UICollectionViewCell) { above = one.superview }
        guard let row = above, let list = row.superview as? UICollectionView else { return nil }
        return (row, list)
    }
}
