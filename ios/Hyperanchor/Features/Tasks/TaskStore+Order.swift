import Foundation

extension TaskStore {
    /// A task dropped into a list sorted for show (`dropTask` on the web): the day's open tasks, as `sort` showed them,
    /// become its own order, and the task takes the place it was dropped in (`index` among the others). Its Undo puts it
    /// back where it was; the rest keep the order they were shown in. The caller switches the order to My order.
    func dropIntoSorted(_ id: String, on day: DayKey, by sort: TaskSort, at index: Int, today: DayKey) -> Notice? {
        guard let task = tasks[id], !task.done else { return nil }
        let base = (Date.now.timeIntervalSince1970 * 1000).rounded()
        let shown = TaskSorting.sorted(tasks(on: day).filter { !$0.done }, by: sort)
        for (i, t) in shown.enumerated() { edit(t.id, TaskPatch(position: base + Double(i) * 1024)) }
        return place(id, on: day, at: index, today: today)
    }
}
