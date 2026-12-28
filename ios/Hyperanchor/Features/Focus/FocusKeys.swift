import SwiftUI
import UIKit

/// Focus's keys on a hardware keyboard (iPad), as on the web: Space finishes the task, → puts it off, V
/// speaks, ⌘Z takes the last action back, Esc and F leave. With the timer open ↑ and ↓ turn the wheel, Return starts the round and Esc
/// closes the timer. While nothing is being typed, a small UIKit responder holds
/// them, ahead of the app's own key commands (which mean other things outside focus: Space ticks the selected row, →
/// steps to the next day) and of the system's focus movement, which would take the arrows.
struct FocusKeys: UIViewRepresentable {
    enum Key { case done, later, speak, undo, leave, longer, shorter, start }

    /// Off under Speak, which has its own, and while the timer's number is being written.
    let active: Bool
    /// The timer is open: its keys.
    let timer: Bool
    let press: (Key) -> Void

    func makeUIView(context: Context) -> Responder {
        Responder()
    }

    func updateUIView(_ view: Responder, context: Context) {
        view.press = press
        view.timer = timer
        view.active = active
        view.claim()
    }

    final class Responder: UIView {
        var press: ((Key) -> Void)?
        var active = true
        var timer = false

        override var canBecomeFirstResponder: Bool { active }
        /// No keyboard comes on screen for it: without one attached, the system would bring its own up as a menu opens.
        override var inputView: UIView? { nothing }
        private let nothing = UIView()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            claim()
        }

        /// Takes the keyboard when it should have it: once on screen, and again when typing is over.
        func claim() {
            guard active, window != nil, !isFirstResponder else { return }
            // After the current update, so a field giving up the keyboard has done so; and again shortly if the screen is
            // still coming up and can't take it yet.
            Task { [weak self] in
                for attempt in 0..<5 {
                    if attempt > 0 { try? await Task.sleep(for: .milliseconds(200)) }
                    guard let self, self.active, self.window != nil else { return }
                    if self.isFirstResponder || self.becomeFirstResponder() { return }
                }
            }
        }

        override var keyCommands: [UIKeyCommand]? {
            keys.map { input, modifiers, _ in
                let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: #selector(pressed(_:)))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        private var keys: [(String, UIKeyModifierFlags, Key)] { timer ? Self.timers : Self.tasks }

        private static let timers: [(String, UIKeyModifierFlags, Key)] = [
            (UIKeyCommand.inputUpArrow, [], .longer), (UIKeyCommand.inputRightArrow, [], .longer), (UIKeyCommand.inputDownArrow, [], .shorter),
            (UIKeyCommand.inputLeftArrow, [], .shorter), ("\r", [], .start), (UIKeyCommand.inputEscape, [], .leave),
        ]
        private static let tasks: [(String, UIKeyModifierFlags, Key)] = [
            (" ", [], .done), (UIKeyCommand.inputRightArrow, [], .later), ("v", [], .speak), ("z", .command, .undo),
            (UIKeyCommand.inputEscape, [], .leave), ("f", [], .leave),
        ]

        @objc private func pressed(_ command: UIKeyCommand) {
            guard let key = keys.first(where: { $0.0 == command.input })?.2 else { return }
            press?(key)
        }
    }
}
