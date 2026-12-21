import SwiftUI

/// iPhone: the place the next task will land in, a row of the list right after the open tasks. While the bar at the
/// bottom has the keyboard it is one card high and kept in view just above the bar (`keepsLandingInView`): a task added
/// from the bar takes that very place in the same frame, and the list moves up by one card with it. Otherwise it takes
/// no room at all.
struct LandingRoom: View {
    nonisolated static let id = "landing"

    let open: Bool

    /// As a card grows with the text.
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        Color.clear
            .frame(height: open ? 50 * scale + TaskCard.gap : 0)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .accessibilityHidden(true)
    }
}

extension ScrollViewProxy {
    /// The place the next task lands in, right above the bar. Said in the change that adds a task, it is one motion
    /// with the row coming in.
    func showLanding() { scrollTo(LandingRoom.id, anchor: .bottom) }
}

extension View {
    /// A list with a `LandingRoom` keeps it above the bar while a new task is being written: as the keyboard comes up,
    /// as a long title makes the bar taller, and when the task goes to another day. (Set on the list, inside the bar.)
    func keepsLandingInView(writing: Bool, day: DayKey, _ proxy: ScrollViewProxy) -> some View {
        modifier(KeepsLandingInView(writing: writing, day: day, proxy: proxy))
    }
}

private struct KeepsLandingInView: ViewModifier {
    let writing: Bool
    let day: DayKey
    let proxy: ScrollViewProxy

    /// Where the list goes under the bar, down the screen.
    @State private var end: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY - $0.safeAreaInsets.bottom } action: { now in
                if writing, now < end { show() }
                end = now
            }
            .onChange(of: writing) { _, writing in if writing { show() } }
            .onChange(of: day) { _, _ in if writing { show() } }
    }

    private func show() {
        withAnimation(TaskActions.motion(Motion.settle)) { proxy.showLanding() }
    }
}
