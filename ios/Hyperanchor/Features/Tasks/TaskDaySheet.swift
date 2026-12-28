import SwiftUI

/// A task's other day, whichever it is: the app's month, with the days that still hold something to do dark and the rest quiet. A tap on
/// a day and the task is off to it; the day it is on has a ring.
struct TaskDaySheet: View {
    let id: String

    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 480
    @State private var range: ClosedRange<DayKey>?
    /// As it was opened: its words are kept while the sheet goes away.
    @State private var task: TaskItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Move to"))
                .type(Tokens.Typography.title2, weight: .semibold)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(task?.title ?? "")
                .type(Tokens.Typography.body)
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .padding(.top, 2)
            CalendarMonth(picked: task?.date, today: clock.today, around: task?.date ?? clock.today, large: true,
                          busy: { day in store.tasks(on: day).contains { !$0.done } },
                          onMonth: { first, last in range = first...last }, onPick: move)
                // (The month begins 8 points in, and its days share the whole width: it keeps to the words over it.)
                .padding(.horizontal, -8)
                .padding(.top, 18)
        }
        .padding(EdgeInsets(top: 24, leading: 24, bottom: 12, trailing: 24))
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .fittedSheet(height: height)
        .onAppear { task = store.task(id) }
        .task(id: range) { if let range { await store.load(range) } }
        .accessibilityIdentifier("taskDay")
    }

    /// The sheet goes first, and the task is then seen to leave.
    private func move(to day: DayKey) {
        dismiss()
        guard let task = store.task(id), task.date != day else { return }
        let actions = TaskActions(store: store, toaster: toaster, today: clock.today), onRoad = router.tab == .roadmap || router.goalOpen
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            guard onRoad else { return actions.move(task, to: day) }
            guard let notice = store.moveSteps([id], to: day, today: clock.today) else { return }
            Haptics.move()
            actions.show(notice)
        }
    }
}
