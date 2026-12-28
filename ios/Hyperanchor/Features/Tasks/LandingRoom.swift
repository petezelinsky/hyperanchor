import SwiftUI

/// iPhone: the place the next task will land in, a row of the list right after the open tasks. While the bar at the
/// bottom has the keyboard it is one card high and kept in view just above the bar (`keepsLandingInView`): a task added
/// from the bar takes that very place in the same frame, and the list moves up by one card with it. Otherwise it takes
/// no room at all, or `least`; it opens and closes with the keyboard, and what is under it moves along. (Where the day's groups are
/// under it, it doesn't open: they stay where they are.)
struct LandingRoom: View {
    nonisolated static let id = "landing"

    let open: Bool
    var least: CGFloat = 0

    /// As a card grows with the text.
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        Room(height: open ? TaskCard.line * scale + TaskCard.gap : least)
            .animation(TaskActions.motion(Motion.settle), value: open)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .accessibilityHidden(true)
    }
}

/// The empty place itself. Its height is worked out for every frame of the way (`Animatable`): a row of a list that only
/// says where it ends up is given its new height at once, and the page jumps by a card.
private struct Room: View, Animatable {
    var height: CGFloat

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    var body: some View {
        Color.clear
            .frame(height: max(0, height))
            .background { RowMeasure(height: max(0, height)) }
    }
}

extension View {
    /// A list with a `LandingRoom` keeps it above the bar while a new task is being written: as the keyboard comes up, as
    /// a task takes the place and it moves on (`open`: how many open tasks the day has), as a long title makes the bar
    /// taller, and when the task goes to another day. (Set on the list, inside the bar.)
    func keepsLandingInView(writing: Bool, day: DayKey, open: Int, _ proxy: ScrollViewProxy) -> some View {
        modifier(KeepsLandingInView(writing: writing, day: day, open: open, proxy: proxy))
    }
}

private struct KeepsLandingInView: ViewModifier {
    let writing: Bool
    let day: DayKey
    let open: Int
    let proxy: ScrollViewProxy

    /// Where the list goes under the bar, down the screen.
    @State private var end: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // A task added: said here, once the list knows its new row, the list moves up in the very change that brings
            // the row in. (Said together with adding it, the list would look for the place where it was before.)
            .onChange(of: open) { was, now in
                if writing, now > was { show(Motion.out(Tokens.Motion.fast)) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY - $0.safeAreaInsets.bottom } action: { now in
                if writing, now < end { follow() }
                end = now
            }
            .onChange(of: writing) { _, writing in if writing { follow() } }
            .onChange(of: day) { _, _ in if writing { follow() } }
    }

    /// As soon as the list has taken in what changed around it: its visible end is only then the new one.
    private func follow() {
        DispatchQueue.main.async { show(Motion.settle) }
    }

    private func show(_ motion: Animation) {
        withAnimation(TaskActions.motion(motion)) { proxy.scrollTo(LandingRoom.id, anchor: .bottom) }
    }
}
