import SwiftUI

/// One task on many days: with no end, or so many of them, and on which of the week; or once a month. A task that repeats already is
/// changed here, or stops.
struct TaskDaysSheet: View {
    let id: String

    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(\.dismiss) private var dismiss
    @State private var count = Run.always
    @State private var days = Weekdays.every
    @State private var height: CGFloat = 520
    /// How many is being written, with the keyboard's figures.
    @State private var counting = false
    /// As it was opened: its words are kept while the sheet goes away after its task.
    @State private var task: TaskItem?
    @State private var run: Run?

    private var today: DayKey { clock.today }
    private var actions: TaskActions { TaskActions(store: store, toaster: toaster, today: today) }

    var body: some View {
        let done = run?.done.count ?? 0, first = max(task?.date ?? today, today)
        let ends = run != nil && !run!.endless && count == run?.count && days == run?.days ? run?.ends ?? today
            : Run.dates(from: run == nil ? first : today, count: max(1, count - done), on: days, without: Set(run?.done.map(\.date) ?? [])).last ?? today
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Repeat"))
                .type(Tokens.Typography.title2, weight: .semibold)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(task?.title ?? "")
                .type(Tokens.Typography.body)
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .padding(.top, 2)
            RunPicker(count: $count, days: $days, always: true, done: run?.endless == true ? 0 : done, ends: ends, today: today, from: first, writes: $counting)
                .padding(.top, 14)
            Group {
                if counting {
                    Button(tr("Done|button")) { counting = false }.accessibilityIdentifier("run.done")
                } else {
                    Button(run != nil ? tr("Save") : count == Run.always ? tr("Repeat|button") : trn(count, "Put on {n} day", "Put on {n} days"), action: keep)
                        .accessibilityIdentifier("days.save")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 20)
            if run != nil {
                Button(tr("Stop repeating"), action: stop)
                    .buttonStyle(QuietButtonStyle())
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("days.stop")
                    .padding(.top, 4)
            }
        }
        .padding(EdgeInsets(top: 24, leading: 24, bottom: run == nil ? 16 : 4, trailing: 24))
        .fixedSize(horizontal: false, vertical: true)
        .animation(Motion.settle, value: count)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .fittedSheet(height: height)
        .onAppear {
            task = store.task(id)
            run = task.flatMap(store.run)
            if let run { (count, days) = (run.endless ? Run.always : run.count, run.days) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("taskDays")
    }

    private func keep() {
        if let run {
            if count != (run.endless ? Run.always : run.count) || days != run.days { store.change(run, count: count, on: days, today: today) }
        } else {
            let notice = store.spread(id, count: count, on: days, today: today)
            Haptics.add()
            actions.show(notice)
        }
        dismiss()
    }

    /// What is on today stays, as a task like any other; the days ahead go.
    private func stop() {
        guard let run else { return }
        let notice = store.giveUp(run, leaving: today)
        Haptics.remove()
        actions.show(notice)
        dismiss()
    }
}
