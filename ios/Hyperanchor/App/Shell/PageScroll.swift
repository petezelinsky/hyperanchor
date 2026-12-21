import SwiftUI

/// iPhone: how far the page on screen has scrolled, for the bar's two rows. It changes on every frame of a scroll, so it
/// has an object of its own, held to the stretch the rows answer to: only the two views that move with it are redrawn,
/// never the page or what holds it.
@MainActor
@Observable
final class PageScroll {
    /// How far the second row has gone up under the first: 0 to its own height.
    private(set) var slide: CGFloat = 0
    /// Something of the page is under the first row.
    private(set) var under = false
    /// The second row's height.
    @ObservationIgnored var height: CGFloat = 50 {
        didSet { if slide > height { slide = height } }
    }

    func moved(to y: CGFloat) {
        let next = min(max(y, 0), height)
        if next != slide { slide = next }
        if under != (y > 4) { under = y > 4 }
    }
}

/// The first row over the page.
struct TopRow: View {
    let scroll: PageScroll

    var body: some View {
        PhoneTopBar(scrolled: scroll.under)
    }
}

/// The second row, on its way up under the first as the page scrolls. Where the first turns to glass (iOS 26) it fades as
/// it goes, so only the page shows through.
struct SlidingDateBar: View {
    let scroll: PageScroll
    /// The second row's height, as it comes out at this text size.
    @Binding var height: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let glass = PhoneTopBar.usesGlass(reduceTransparency: reduceTransparency)
        PhoneDateBar()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                height = $0
                scroll.height = $0
            }
            .offset(y: -scroll.slide)
            .opacity(glass ? 1 - scroll.slide / max(height, 1) : 1)
            // Tucked away under the first row, it is out of the finger's way too.
            .allowsHitTesting(scroll.slide < height - 1)
    }
}

extension View {
    /// Follows how far the page on screen has scrolled (iOS 18 and later; before, the bar's second row stays).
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
                if enabled, let y { scroll.moved(to: y) }
            }
        } else {
            content
        }
    }
}
