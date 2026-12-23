import SwiftUI

/// Tasks just finished stay where they are while their ticks play, then go down to what's done together (the web's
/// `settle`). Each new tick gives them all a little longer, so a run of boxes can be ticked one after another without the
/// list moving under the finger.
@MainActor
@Observable
final class JustTicked {
    /// How long they stay after the last tick (the web's `SETTLE`).
    static let pause: Duration = .milliseconds(800)

    private(set) var ids: Set<String> = []
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// `editing`: a title is being written in the list by the time they go. (The line for a next part closes: it is done.)
    func hold(_ id: String, in store: TaskStore, _ router: Router, editing: @escaping @MainActor () -> Bool) {
        if router.typingPart == id { router.typingPart = nil }
        ids.insert(id)
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled, let self else { return }
            animated(TaskActions.motion(Motion.travel)) {
                // The pick doesn't go down with a task that is done: it is let go.
                if let picked = router.selectedTask, self.ids.contains(picked), store.task(picked)?.done == true, !editing() {
                    router.selectedTask = nil
                }
                self.ids = []
            }
        }
    }

    /// Another day is on screen: nothing is left to wait for.
    func clear() {
        timer?.cancel()
        ids = []
    }
}
