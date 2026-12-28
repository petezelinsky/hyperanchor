import SwiftUI
import UIKit

/// Where a list opens (set in its background): where it was left, when the pages' row brings its page back with the same on
/// it (`PagePlaces`); else at one of its rows, or at its top. It is there before the list is first seen; at a row, again once
/// what it lists has been read, and whenever the row has moved, as the rows above it come in, unless the person has scrolled
/// by then.
struct ListStart: UIViewRepresentable {
    let list: PagePlaces.List
    /// What the list shows: another one opens anew.
    var page: AnyHashable = 0
    /// The row it opens at, counted from its first (nil: where it opens by itself, at its top).
    var row: Int?
    /// What it lists has come from the server, now or at another time.
    var read = true
    /// Something is being written in it: it stays where it is.
    var busy = false
    @Environment(Router.self) private var router
    @Environment(PageScroll.self) private var bar: PageScroll?

    func makeUIView(context: Context) -> Probe { Probe(list, router.places) }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.bar = bar
        probe.busy = busy
        probe.aim(at: row, of: page, read: read)
    }

    final class Probe: UIView {
        weak var bar: PageScroll?
        var busy = false
        private let name: PagePlaces.List
        private let places: PagePlaces
        private var page: AnyHashable?
        private var row: Int?
        private var read = false
        /// It has yet to be brought to `row`.
        private var due = false
        /// Where it was brought the last time (nil: not opened yet).
        private var brought: CGFloat?
        /// It stood there still as what it lists changed. (The list shifts by itself as rows over the ones in sight come or go.)
        private var held = false
        /// What it lists had been read by then.
        private var settled = false
        /// The person has moved it, or written in it, before that.
        private var theirs = false
        private var drags: NSKeyValueObservation?
        /// Where it was left, until it is there again: what stood over that place may take a moment to come.
        private var back: PagePlaces.Place?
        /// It was brought back to where it was left, and not to its row: it stays there.
        private var stays = false
        private var growth: NSKeyValueObservation?
        /// The list, once it was found.
        private weak var known: UIScrollView?

        init(_ name: PagePlaces.List, _ places: PagePlaces) {
            self.name = name
            self.places = places
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        func aim(at row: Int?, of page: AnyHashable, read: Bool) {
            guard page != self.page || row != self.row || read != self.read else { return }
            if page != self.page {
                back = self.page == nil ? places.take(name, of: page) : nil
                stays = back != nil
                (brought, settled, theirs) = (nil, false, false)
            }
            // (Asked now, before the list takes the change in.)
            if !due, let brought, let known { held = abs(known.contentOffset.y - brought) <= 1 }
            self.page = page
            self.row = row
            self.read = read
            due = row != nil && !stays
            // With everything that changed in this update: the list has its new rows by then, and nothing is drawn yet.
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if known == nil { known = list }
            if back != nil { comeBack() } else { open() }
        }

        /// The page goes: its list is left where it stands.
        override func willMove(toWindow next: UIWindow?) {
            super.willMove(toWindow: next)
            guard next == nil, window != nil, let page, let list = known else { return }
            let edge = list.adjustedContentInset, at = list.contentOffset
            var place = PagePlaces.Place(of: page, at: CGPoint(x: at.x + edge.left, y: at.y + edge.top))
            if let rows = list as? UICollectionView, let first = rows.indexPathsForVisibleItems.min(), let frame = rows.layoutAttributesForItem(at: first)?.frame {
                place.row = (first, at.y - frame.minY)
            }
            places.keep(name, place)
        }

        // MARK: At a row

        private func open() {
            guard due, let row, let list = known as? UICollectionView else { return }
            list.layoutIfNeeded()
            guard list.numberOfSections > 0, row < list.numberOfItems(inSection: 0) else { return }
            due = false
            // Moved since then, it is left alone. (While its rows come in, the list shifts by itself as they get their
            // heights: only a finger tells then, or something being written.)
            if busy, !settled { theirs = true }
            if brought != nil, settled ? !held : theirs { return }
            let first = IndexPath(item: 0, section: 0), path = IndexPath(item: row, section: 0)
            // (Where the first row stands at rest.)
            bring(list, to: path, at: row > 0 ? .top : nil) { -list.adjustedContentInset.top + $0 - (list.layoutAttributesForItem(at: first)?.frame.minY ?? 0) }
            settled = read
            drags = settled ? nil : drags ?? list.observe(\.contentOffset) { [weak self] list, _ in
                MainActor.assumeIsolated { if list.isTracking || list.isDecelerating { self?.theirs = true } }
            }
            tell(list)
        }

        // MARK: Back where it was left

        private func comeBack() {
            guard let back, let list = known else { return }
            list.layoutIfNeeded()
            if let rows = list as? UICollectionView, let was = back.row {
                if let row = Self.row(at: was.path, in: rows) { bring(rows, to: row, at: .top) { $0 + (row == was.path ? was.gone : 0) } }
                return came()
            }
            if growth == nil {
                growth = list.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.follow() } }
                // (What comes later than that comes on its own.)
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(400))
                    self?.came()
                }
            }
            follow()
        }

        /// As near to where it was left as what there is by now allows.
        private func follow() {
            guard let back, let list = known, !list.isTracking, !list.isDecelerating else { return came() }
            let edge = list.adjustedContentInset
            func most(_ size: CGFloat, _ room: CGFloat, _ before: CGFloat, _ after: CGFloat) -> CGFloat { max(0, size + before + after - room) }
            let far = CGPoint(x: most(list.contentSize.width, list.bounds.width, edge.left, edge.right),
                              y: most(list.contentSize.height, list.bounds.height, edge.top, edge.bottom))
            let to = CGPoint(x: max(0, min(back.at.x, far.x)) - edge.left, y: max(0, min(back.at.y, far.y)) - edge.top)
            if abs(list.contentOffset.x - to.x) > 0.5 || abs(list.contentOffset.y - to.y) > 0.5 {
                UIView.performWithoutAnimation { list.contentOffset = to }
            }
            tell(list)
        }

        private func came() {
            guard back != nil else { return }
            back = nil
            growth = nil
        }

        /// The row that was there; gone by now, the last one before it.
        private static func row(at path: IndexPath, in list: UICollectionView) -> IndexPath? {
            for section in (0..<min(path.section + 1, list.numberOfSections)).reversed() {
                let last = list.numberOfItems(inSection: section) - 1
                if last >= 0 { return IndexPath(item: section == path.section ? min(path.item, last) : last, section: section) }
            }
            return nil
        }

        // MARK: Both

        /// Brings a row into sight, and the list to where `place` says with that row's top there. Each time rows come into view
        /// their heights are known better: until it stands where it should.
        private func bring(_ list: UICollectionView, to path: IndexPath, at edge: UICollectionView.ScrollPosition?, _ place: (CGFloat) -> CGFloat) {
            UIView.performWithoutAnimation {
                if let edge {
                    list.scrollToItem(at: path, at: edge, animated: false)
                    list.layoutIfNeeded()
                }
                for _ in 0..<3 {
                    let top = -list.adjustedContentInset.top
                    let end = max(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
                    let y = min(end, max(top, place(list.layoutAttributesForItem(at: path)?.frame.minY ?? 0)))
                    guard abs(list.contentOffset.y - y) > 0.5 else { break }
                    list.contentOffset.y = y
                    list.layoutIfNeeded()
                }
            }
            brought = list.contentOffset.y
            tell(list)
        }

        /// The row on top is told at once whether the page is under it.
        private func tell(_ list: UIScrollView) {
            guard case .page(let tab) = name else { return }
            bar?.opened(tab, at: list.contentOffset.y + list.adjustedContentInset.top)
        }

        /// The list this stands behind: the next one over it. (A page on its way out may have a list of its own, under it.)
        private var list: UIScrollView? {
            var behind: UIView = self
            while let above = behind.superview {
                let next = above.subviews.drop { $0 !== behind }.dropFirst()
                if let list = next.lazy.compactMap(Self.list(in:)).first { return list }
                behind = above
            }
            return nil
        }

        private static func list(in view: UIView) -> UIScrollView? {
            view as? UIScrollView ?? view.subviews.lazy.compactMap(list(in:)).first
        }
    }
}
