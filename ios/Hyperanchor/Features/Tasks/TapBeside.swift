import SwiftUI
import UIKit

/// Set in a list's background: a tap on the page beside its rows. (The list lies over its background and takes every tap, and
/// a tap put on the list itself comes with those on its rows, too.)
struct TapBeside: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) { probe.action = action }

    final class Probe: UIView, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        private lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            return tap
        }()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard tap.view == nil, let list else { return }
            list.addGestureRecognizer(tap)
        }

        @objc private func tapped() { action() }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let list = gestureRecognizer.view as? UICollectionView else { return false }
            return list.indexPathForItem(at: touch.location(in: list)) == nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        private var list: UICollectionView? {
            var behind: UIView = self
            while let above = behind.superview {
                let next = above.subviews.drop { $0 !== behind }.dropFirst()
                if let list = next.lazy.compactMap(Self.list(in:)).first { return list }
                behind = above
            }
            return nil
        }

        private static func list(in view: UIView) -> UICollectionView? {
            view as? UICollectionView ?? view.subviews.lazy.compactMap(list(in:)).first
        }
    }
}
