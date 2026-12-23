import SwiftUI
import UIKit

/// Focus's keys on a hardware keyboard (iPad), as on the web: Space finishes the task, → puts it off, N jots a thought
/// down, V speaks, ⌘Z takes the last action back, Esc and F leave. While nothing is being typed, a small UIKit responder holds
/// them, ahead of the app's own key commands (which mean other things outside focus: Space ticks the selected row, →
/// steps to the next day) and of the system's focus movement, which would take the arrows.
struct FocusKeys: UIViewRepresentable {
    enum Key { case done, later, jot, speak, undo, leave }

    /// Off while the line at the foot is being typed in: the keys are the text's then. (And under Speak, which has its own.)
    let active: Bool
    let press: (Key) -> Void

    func makeUIView(context: Context) -> Responder {
        Responder()
    }

    func updateUIView(_ view: Responder, context: Context) {
        view.press = press
        view.active = active
        view.claim()
    }

    final class Responder: UIView {
        var press: ((Key) -> Void)?
        var active = true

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
            Self.keys.map { input, modifiers, _ in
                let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: #selector(pressed(_:)))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        private static let keys: [(String, UIKeyModifierFlags, Key)] = [
            (" ", [], .done), (UIKeyCommand.inputRightArrow, [], .later), ("n", [], .jot), ("v", [], .speak), ("z", .command, .undo),
            (UIKeyCommand.inputEscape, [], .leave), ("f", [], .leave),
        ]

        @objc private func pressed(_ command: UIKeyCommand) {
            guard let key = Self.keys.first(where: { $0.0 == command.input })?.2 else { return }
            press?(key)
        }
    }
}
