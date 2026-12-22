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
    /// Something of the page is under the second row, which is still in its place: the page opened further down.
    private(set) var underSecond = false
    /// The second row's height.
    @ObservationIgnored var height: CGFloat = 50 {
        didSet { if slide > height { slide = height } }
    }
    /// How far down the page opened (this week's list opens at today). The second row is in its place there, and goes up as
    /// the page scrolls on from it; above it, the page goes under the row.
    @ObservationIgnored var start: CGFloat = 0

    func moved(to y: CGFloat) {
        let next = min(max(y - start, 0), height)
        if next != slide { slide = next }
        if under != (y > 4) { under = y > 4 }
        if underSecond != (y - next > 4) { underSecond = y - next > 4 }
    }
}

/// The first row over the page.
struct TopRow: View {
    let scroll: PageScroll

    var body: some View {
        PhoneTopBar(scrolled: scroll.under)
    }
}

/// The second row, on its way up under the first as the page scrolls; it fades as it goes.
struct SlidingDateBar: View {
    let scroll: PageScroll
    /// The second row's height, as it comes out at this text size.
    @Binding var height: CGFloat

    var body: some View {
        PhoneDateBar()
            // What goes under it fades into the page's white, as under the first row.
            .background(alignment: .bottom) {
                LinearGradient(colors: [.surface, Color.surface.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
                    .offset(y: 16)
                    .opacity(scroll.underSecond ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                height = $0
                scroll.height = $0
            }
            .offset(y: -scroll.slide)
            .opacity(1 - scroll.slide / max(height, 1))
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
