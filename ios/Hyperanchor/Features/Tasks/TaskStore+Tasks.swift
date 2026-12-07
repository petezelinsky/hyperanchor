import Foundation

extension TaskStore {
    /// Claude's guess for a task added before the guess came: it goes on the task unless the task was sized meanwhile.
    /// Not something the person did, so there's nothing to take back.
    func fillSize(_ id: String, _ size: TaskSize) {
        guard let task = task(id), task.size == nil else { return }
        edit(id, TaskPatch(size: size))
    }
}
