import SwiftUI

// What the agent tells someone in their first days, under the day's tasks (`FirstSteps`): one thing at a time, and the first task
// shows it.

struct LessonRow: View {
    let lesson: FirstSteps.Lesson
    let today: DayKey
    /// The agent is on its way here.
    var waits = false
    var place: (CGRect) -> Void = { _ in }
    let act: () -> Void
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What stands there; the next thing comes a moment after the last one was done.
    @State private var told: FirstSteps.Lesson?
    @State private var glad = false
    /// Its words change in two beats, out and in, as the agent's do on its page.
    @State private var turns = false

    var body: some View {
        let lesson = told ?? lesson
        AgentLine(says: Self.words(lesson), act: Self.acts(lesson).map { ($0, act) }, close: end, glad: glad, waits: waits, turns: turns, place: place)
            .padding(.leading, narrow ? TaskCard.mark : 12)
            .padding(.trailing, narrow ? TaskCard.margin : 0)
            .padding(.top, 22)
            .padding(.bottom, 12)
            .growsInList()
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .task(id: self.lesson) {
                FirstSteps.shared.tells(self.lesson, on: today)
                guard let told, told != self.lesson else { return self.told = self.lesson }
                glad = true
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                turns = true
                try? await Task.sleep(for: .seconds(0.12))
                (self.told, glad, turns) = (self.lesson, false, false)
            }
            .accessibilityIdentifier("lesson")
    }

    private func end() {
        Haptics.select()
        animated(TaskActions.motion(Motion.out())) { FirstSteps.shared.end() }
    }

    private static func words(_ lesson: FirstSteps.Lesson) -> String {
        switch lesson {
        case .tick: tr("That’s a task. Tap its circle when it’s done.")
        case .move: tr("Not today? Swipe a task left, and it goes to tomorrow.")
        case .open: tr("Tap a task to open it: its parts, another day, Focus.")
        case .goal: tr("Something bigger in mind? Make it a goal.")
        case .agent: tr("Want a hand? I can plan the whole week for you.")
        }
    }

    private static func acts(_ lesson: FirstSteps.Lesson) -> String? {
        switch lesson {
        case .tick, .move, .open: nil
        case .goal: tr("Set a goal")
        case .agent: tr("Plan my week")
        }
    }
}

/// The task shows what was just said of it: a ring goes out from its circle, or its card gives way to the left and lets the arrow be
/// seen. A few times, and then it is quiet.
struct LessonShown: ViewModifier {
    let lesson: FirstSteps.Lesson?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var at = false

    /// How far the card gives way.
    private static let gives: CGFloat = 58

    func body(content: Content) -> some View {
        content
            .offset(x: lesson == .move && at ? -Self.gives : 0)
            .background(alignment: .trailing) {
                if lesson == .move {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.ink2)
                        .frame(width: Self.gives - TaskCard.gap)
                        .frame(maxHeight: .infinity)
                        .background(.press, in: RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous))
                        .scaleEffect(at ? 1 : 0.7, anchor: .trailing)
                        .opacity(at ? 1 : 0)
                }
            }
            .overlay(alignment: .topLeading) {
                if lesson == .tick {
                    Circle()
                        .strokeBorder(.ink, lineWidth: 1.5)
                        .frame(width: TaskCard.box, height: TaskCard.box)
                        .scaleEffect(at ? 2.3 : 1)
                        .opacity(at ? 0 : 0.6)
                        .frame(width: TaskCard.box, height: TaskCard.line)
                        .padding(.leading, 12)
                        .opacity(reduceMotion ? 0 : 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task(id: lesson) {
                at = false
                guard let lesson, !reduceMotion else { return }
                try? await Task.sleep(for: .seconds(1.6))
                for _ in 0..<4 {
                    guard !Task.isCancelled else { break }
                    if lesson == .tick {
                        withAnimation(.easeOut(duration: 1.1)) { at = true }
                        try? await Task.sleep(for: .seconds(1.5))
                        at = false
                    } else {
                        withAnimation(.spring(duration: 0.5, bounce: 0.12)) { at = true }
                        try? await Task.sleep(for: .seconds(1.1))
                        withAnimation(.spring(duration: 0.55, bounce: 0.18)) { at = false }
                    }
                    try? await Task.sleep(for: .seconds(2.6))
                }
                if Task.isCancelled { withAnimation(.easeOut(duration: Tokens.Motion.base)) { at = false } }
            }
    }
}
