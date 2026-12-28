import SwiftUI

/// The agent's greeting on Tasks, from its first word to its end. It names what a task can be written with, said into or begun
/// with, and each of them answers as it is named. Once there is a task the words go out, the tasks go up into their room, over the
/// face, and it comes out from under them, small now, in the line that stands there from now on.
@MainActor
@Observable
final class Greeting {
    /// It stands on the page, or is on its way out.
    private(set) var there = false
    private(set) var leaves = false
    /// How far the face has come (0…1); nil: it isn't on its way.
    private(set) var flight: CGFloat?
    /// What was named just now.
    private(set) var calls = ComposerBar.Calls()
    /// Where the face stood in the window, and where it goes; nil: there is no line for it to go to.
    @ObservationIgnored var from = CGRect.zero
    var to: CGRect?

    func begin() { (there, leaves, flight) = (true, false, nil) }

    /// "Write it, say it": the field and Speak show themselves.
    func call() async {
        guard !AgentHead.met.contains(.tasks), !UIAccessibility.isReduceMotionEnabled else { return }
        try? await Task.sleep(for: .seconds(0.7))
        guard !Task.isCancelled, there, !leaves else { return }
        calls.field += 1
        try? await Task.sleep(for: .seconds(0.26))
        guard !Task.isCancelled, there, !leaves else { return }
        calls.speak += 1
    }

    /// There is a task. `seen`: the page is in sight, and nothing is being written.
    func leave(seen: Bool) {
        guard there, !leaves else { return }
        guard seen, !UIAccessibility.isReduceMotionEnabled else { return animated(TaskActions.motion(Motion.settle)) { there = false } }
        withAnimation(Motion.settle) { leaves = true }
        flight = 0
        Task {
            try? await Task.sleep(for: .seconds(0.2))
            withAnimation(Motion.settle) { there = false }
            withAnimation(.spring(duration: 0.62, bounce: 0.2)) { flight = 1 } completion: { (self.flight, self.leaves) = (nil, false) }
        }
    }
}

extension View {
    /// How much room a list has, as it is first laid out and whenever that changes. The keyboard takes its part in a movement of the
    /// system's, which pulls about whatever is laid out anew within it: the page hears of that right after it has begun (`moves`),
    /// and makes room in a movement of its own.
    func onRoom(_ told: @escaping (_ size: CGSize, _ moves: Bool) -> Void) -> some View { modifier(OnRoom(told: told)) }

    /// A row of a list that grows and shrinks by itself: the list is told of every height on the way (`RowMeasure`). Where it is
    /// ahead of that (it goes by the last height as rows come and go), the row keeps to its top: in the middle it would jump.
    func growsInList() -> some View {
        fixedSize(horizontal: false, vertical: true)
            .background { GeometryReader { RowMeasure(height: $0.size.height) } }
            .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The same for a row that has a height of its own to go to, with what is in it in the middle of its first `middle` points.
    func growsInList(least: CGFloat, middle: CGFloat) -> some View { AtLeast(height: least, middle: middle) { self }.growsInList() }
}

/// (Not a frame: the list, asking for the height of one on its way, is told the last one at once, and the row jumps.)
private struct AtLeast: Layout {
    var height: CGFloat
    var middle: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(height, middle) }
        set { (height, middle) = (newValue.first, newValue.second) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height }.reduce(height, max))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let high = view.sizeThatFits(.init(width: bounds.width, height: nil)).height
            view.place(at: CGPoint(x: bounds.midX, y: bounds.minY + max(0, (middle - high) / 2)), anchor: .top, proposal: .init(width: bounds.width, height: nil))
        }
    }
}

private struct OnRoom: ViewModifier {
    let told: (CGSize, Bool) -> Void
    @State private var last: CGSize?

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            let moves = last?.width == size.width
            last = size
            if moves { Task { told(size, true) } } else { told(size, false) }
        }
    }
}

/// The face on its way from the greeting to its line, under the list's cards.
struct FaceInFlight: View {
    let greeting: Greeting

    var body: some View {
        if let along = greeting.flight { Flight(along: along, greeting: greeting) }
    }

    private struct Flight: View, Animatable {
        var along: CGFloat
        let greeting: Greeting

        nonisolated var animatableData: CGFloat {
            get { along }
            set { along = newValue }
        }

        var body: some View {
            let from = greeting.from, to = greeting.to ?? from.insetBy(dx: from.width * 0.2, dy: from.height * 0.2)
            // (Down first, and then aside.)
            let aside = along < 1 && along > 0 ? along * along * (3 - 2 * along) : along
            GeometryReader { page in
                let origin = page.frame(in: .global).origin
                AgentLooks(look: .glad, size: from.width)
                    .foregroundStyle(.ink)
                    .scaleEffect((from.width + (to.width - from.width) * along) / max(1, from.width))
                    .position(x: from.midX + (to.midX - from.midX) * aside - origin.x, y: from.midY + (to.midY - from.midY) * along - origin.y)
                    .opacity(greeting.to == nil ? 1 - along : 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
