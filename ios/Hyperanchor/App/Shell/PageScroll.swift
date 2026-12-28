import SwiftUI

/// iPhone: whether the page on screen has scrolled under the row on top. It has an object of its own: only the row is
/// redrawn for it, never the page or what holds it.
@MainActor
@Observable
final class PageScroll {
    private(set) var under = false
    @ObservationIgnored private var page: Router.Tab?

    /// Another page has come on: it starts at its top (the goals, beside their Roadmap, as far down as they were left).
    func began(_ tab: Router.Tab, at y: CGFloat = 0) {
        guard tab != page else { return }
        page = tab
        moved(to: y)
    }

    /// The page opened further down, or was brought back to where it was left. (Before iOS 18 nobody would tell of its way from
    /// there: the row stays as it is.)
    func opened(_ tab: Router.Tab, at y: CGFloat) {
        guard #available(iOS 18, *) else { return }
        page = tab
        moved(to: y)
    }

    func moved(to y: CGFloat) {
        if under != (y > 4) { under = y > 4 }
    }
}

/// The row over the page.
struct TopRow: View {
    let scroll: PageScroll

    var body: some View { PhoneTopBar(scrolled: scroll.under) }
}

extension View {
    /// Follows how far the page on screen has scrolled (iOS 18 and later).
    func tracksPageScroll(_ scroll: PageScroll, enabled: Bool) -> some View {
        modifier(ScrollTracker(scroll: scroll, enabled: enabled))
    }
}

private struct ScrollTracker: ViewModifier {
    let scroll: PageScroll
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            // A sideways strip inside the page (wider than it is shown) doesn't move the bar.
            content.onScrollGeometryChange(for: CGFloat?.self) { g in
                g.contentSize.width > g.containerSize.width + 1 ? nil : g.contentOffset.y + g.contentInsets.top
            } action: { _, y in
                guard enabled, let y else { return }
                if let motion = KeyboardRide.shared.leaving {
                    withAnimation(motion) { scroll.moved(to: y) }
                } else {
                    scroll.moved(to: y)
                }
            }
        } else {
            content
        }
    }
}
