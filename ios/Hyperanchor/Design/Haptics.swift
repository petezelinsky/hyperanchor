import SwiftUI
import UIKit

/// What the hand feels, in one place. A touch that changes something answers, and each kind of change has its own
/// feel, so the hand can tell them apart without the eye:
///
/// - `open`: something comes up in front (the menu, a sheet, Focus, Speak): one soft, light tap, as the thing starts
///   to move. Closing is silent: the thing going away is its own answer.
/// - `select`: one of several is picked (a tab, a segment, a day, a bar under the finger): the system's selection tick.
/// - `add`: something new is there (a task, a goal, a step): a soft, rounded tap.
/// - `done`: a task is ticked: a soft tap with more weight to it. Opening it again is only a selection tick.
/// - `move`: something went to another place (another day, a drop): a light, crisp tap; `lift` when it is picked up.
/// - `remove`: something is taken away (a task deleted, Undo still there): a firmer tap.
/// - `success`: something larger landed whole (the tasks spoken, a goal reached): the system's success pattern.
/// - `warning`: before something that can't be taken back; `error`: it didn't work.
///
/// Nothing here plays for what the person didn't do (data arriving, timers, the page loading), and never twice for
/// one touch: a control that ticks by itself (a switch, a picker, a context menu) is left to the system. iOS's own
/// setting (Settings › Sounds & Haptics › System Haptics) turns all of it off; an iPad has none.
@MainActor
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notice = UINotificationFeedbackGenerator()

    /// Something comes up in front.
    static func open() {
        soft.impactOccurred(intensity: 0.55)
    }

    /// One of several is picked.
    static func select() {
        selection.selectionChanged()
    }

    /// Something new is there.
    static func add() {
        soft.impactOccurred(intensity: 0.75)
    }

    /// A task is ticked done.
    static func done() {
        soft.impactOccurred(intensity: 0.9)
    }

    /// A box is ticked, or opened again.
    static func ticked(_ done: Bool) {
        if done { self.done() } else { select() }
    }

    /// Something is picked up, to be moved.
    static func lift() {
        medium.impactOccurred(intensity: 0.8)
    }

    /// Something went to another place.
    static func move() {
        light.impactOccurred()
    }

    /// Something is taken away (and Undo is still there).
    static func remove() {
        medium.impactOccurred(intensity: 0.7)
    }

    /// A step along a dial or a scale (the timer's length, a lens charging).
    static func step() {
        rigid.impactOccurred(intensity: 0.45)
    }

    /// Something larger landed whole.
    static func success() {
        notice.notificationOccurred(.success)
    }

    /// Before something that can't be taken back.
    static func warning() {
        notice.notificationOccurred(.warning)
    }

    /// It didn't work.
    static func error() {
        notice.notificationOccurred(.error)
    }

    /// The touch is down on something that will answer: the engine wakes, so the answer comes without a lag.
    static func ready() {
        soft.prepare()
        selection.prepare()
    }
}

extension View {
    /// The soft tap of something coming up in front, as `shown` turns true (see `Haptics.open`).
    func feelsOpening(_ shown: Bool) -> some View {
        onChange(of: shown) { _, now in
            if now { Haptics.open() }
        }
    }
}
