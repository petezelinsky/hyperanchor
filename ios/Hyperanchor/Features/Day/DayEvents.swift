import EventKitUI
import SwiftUI

/// What the day already holds, over its tasks: a line each, without a card, for there is nothing to tick. The words stand where a task's
/// do, the time where its size is. What is over today goes by itself. A tap opens it, as in iOS's own Calendar.
struct DayEvents: View {
    let events: [DayEvent]
    let isToday: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.narrowWindow) private var narrow
    /// All of a day that is full.
    @State private var all = false
    @State private var opened: DayEvent?

    static let line: CGFloat = 34
    private static let few = 4

    var body: some View {
        TimelineView(.everyMinute) { time in
            let left = isToday ? events.filter { !model.calendar.isOver($0, now: time.date) } : events
            let shown = all || left.count <= Self.few ? left : Array(left.prefix(Self.few - 1))
            VStack(spacing: 0) {
                ForEach(shown) { event in
                    Button { opened = event } label: { row(event, on: isToday && model.calendar.isOn(event, now: time.date)) }
                        .buttonStyle(PressableStyle())
                        .disabled(event.event == nil)
                        .accessibilityIdentifier("day.event")
                }
                if shown.count < left.count {
                    Button { withAnimation(TaskActions.motion(Motion.settle)) { all = true } } label: {
                        line { Text(trn(left.count - shown.count, "{n} more", "{n} more")).foregroundStyle(.ink3) } end: { EmptyView() }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.bottom, left.isEmpty ? 0 : 6)
        }
        .padding(.leading, narrow ? TaskCard.mark : 12)
        .padding(.trailing, narrow ? TaskCard.margin + 14 : 14)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .sheet(item: $opened) { event in
            if let id = event.event { EventDetails(store: model.calendar.store, id: id).ignoresSafeArea() }
        }
    }

    private func row(_ event: DayEvent, on: Bool) -> some View {
        line {
            Text(event.title).foregroundStyle(on ? .ink : .ink2)
        } end: {
            if on { Text(tr("Now")).foregroundStyle(.ink) } else if let start = event.start { Text(Dates.time(start)).foregroundStyle(.ink3) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(event.event == nil ? "" : tr("Opens it in the calendar"))
    }

    private func line(@ViewBuilder _ words: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: 0) {
            Capsule().fill(.checkRing).frame(width: 2.5, height: 14)
                .frame(width: TaskCard.box)
                .frame(width: TaskCard.column, alignment: .leading)
                .accessibilityHidden(true)
            words()
                .font(.token(Tokens.Typography.callout))
                .lineLimit(1)
            Spacer(minLength: 12)
            end()
                .font(.token(Tokens.Typography.footnote))
                .monospacedDigit()
                .fixedSize()
        }
        .frame(minHeight: Self.line)
        .contentShape(Rectangle())
    }
}

/// iOS's own page for an event: when and where, who comes, the way to join; it can be changed there.
private struct EventDetails: UIViewControllerRepresentable {
    let store: EKEventStore
    let id: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UINavigationController {
        let page = EKEventViewController()
        page.event = store.event(withIdentifier: id)
        page.allowsEditing = true
        page.allowsCalendarPreview = true
        page.delegate = context.coordinator
        page.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { _ in context.coordinator.close() })
        return UINavigationController(rootViewController: page)
    }

    func updateUIViewController(_ page: UINavigationController, context: Context) {}
    func makeCoordinator() -> Hand { Hand { dismiss() } }

    final class Hand: NSObject, EKEventViewDelegate {
        let close: () -> Void
        init(_ close: @escaping () -> Void) { self.close = close }
        func eventViewController(_ controller: EKEventViewController, didCompleteWith action: EKEventViewAction) { close() }
    }
}
