import SwiftUI
import UIKit

/// Where a list opens (set in its background): at one of its rows, or at its top. It is there before the list is first
/// seen; and again once what it lists has been read, and whenever the row has moved, as the rows above it come in, unless
/// the person has scrolled by then.
struct ListStart: UIViewRepresentable {
    /// What the list shows: another one opens anew.
    let page: DayKey
    /// The row it opens at, counted from its first (nil: its top).
    let row: Int?
    /// What it lists has come from the server, now or at another time.
    var read = true
    /// Told how far down from its top the list opened.
    let opened: (CGFloat) -> Void

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.opened = opened
        probe.aim(at: row ?? 0, of: page, read: read)
    }

    final class Probe: UIView {
        var opened: (CGFloat) -> Void = { _ in }
        private var page: DayKey?
        private var row = 0
        private var read = false
        /// It has yet to be brought to `row`.
        private var due = false
        /// Where it was left the last time (nil: not opened yet).
        private var left: CGFloat?

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        func aim(at row: Int, of page: DayKey, read: Bool) {
            guard page != self.page || row != self.row || read != self.read else { return }
            if page != self.page { left = nil }
            self.page = page
            self.row = row
            self.read = read
            due = true
            // With everything that changed in this update: the list has its new rows by then, and nothing is drawn yet.
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            open()
        }

        private func open() {
            guard due, let list else { return }
            list.layoutIfNeeded()
            guard list.numberOfSections > 0, row < list.numberOfItems(inSection: 0) else { return }
            due = false
            if let left, abs(left - list.contentOffset.y) > 1 { return }
            let top = -list.adjustedContentInset.top
            UIView.performWithoutAnimation {
                if row > 0 {
                    list.scrollToItem(at: IndexPath(item: row, section: 0), at: .top, animated: false)
                    list.layoutIfNeeded()
                }
                // Each time rows come into view their heights are known better: until it stands where it should.
                for _ in 0..<3 {
                    let start = start(in: list)
                    guard abs(list.contentOffset.y - start) > 0.5 else { break }
                    list.contentOffset.y = start
                    list.layoutIfNeeded()
                }
            }
            left = list.contentOffset.y
            opened(list.contentOffset.y - top)
        }

        /// How far the list is scrolled with `row` where its first row stands at rest, or at its end, when there isn't
        /// enough under that row to bring it there.
        private func start(in list: UICollectionView) -> CGFloat {
            let top = -list.adjustedContentInset.top
            let end = max(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
            func y(_ row: Int) -> CGFloat { list.layoutAttributesForItem(at: IndexPath(item: row, section: 0))?.frame.minY ?? 0 }
            return min(end, max(top, top + y(row) - y(0)))
        }

        /// The list this stands behind: the next one over it. (A page on its way out may have a list of its own, under it.)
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
