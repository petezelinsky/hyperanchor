import Combine
import SwiftUI

/// `withAnimation` for a change of what is shared (the tasks, the router, the settings), wherever it is made. (A view's own
/// state, changed by its own button or gesture, needs no more than `withAnimation`.)
///
/// A menu's item, a task that has waited, a field's delegate are no events of SwiftUI's. When a change animated there comes
/// while another still waits to be drawn (a task picked, then its card opened), SwiftUI draws at once, in the middle of it:
/// the first view told of the change is drawn as it was, and isn't told again. Which view that is differs from launch to
/// launch, so now and then a card would stay closed, or a deleted task stay in its list. Made as an event of SwiftUI's own,
/// as a tap makes it, the change reaches every view.
@MainActor
@discardableResult
func animated<Result>(_ animation: Animation?, _ change: () -> Result) -> Result {
    AsEvent.run { withAnimation(animation, change) }
}

/// Makes a change as an event of SwiftUI's own (see `animated`). It is made by the time `run` returns.
@MainActor
enum AsEvent {
    fileprivate static let changes = PassthroughSubject<Change, Never>()

    static func run<Result>(_ change: () -> Result) -> Result {
        withoutActuallyEscaping(change) { change in
            var result: Result?
            let once = Change { result = change() }
            changes.send(once)
            // With no window to take it (a unit test), or in the middle of another event, it is made here.
            once.make()
            return result!
        }
    }

    /// Made once, by whoever comes first.
    @MainActor
    fileprivate final class Change {
        private var change: (() -> Void)?

        init(_ change: @escaping () -> Void) { self.change = change }

        func make() {
            guard let change else { return }
            self.change = nil
            change()
        }
    }
}

extension View {
    /// The window's root: takes the changes `AsEvent` makes.
    func takesChanges() -> some View {
        onReceive(AsEvent.changes) { $0.make() }
    }
}
