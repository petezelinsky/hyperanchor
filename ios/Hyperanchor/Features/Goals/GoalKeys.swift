import SwiftUI
import UIKit

/// Goals' keys on a hardware keyboard (iPad), as on the web: on the page ← → go through the cards, ↵ (or Space) opens the
/// one in front, ↓ what was done with it, N a new goal; on a goal open, Esc closes it and ⌘↵ saves it. While nothing is
/// being typed, a small UIKit responder holds them, ahead of the app's own key commands (which mean other things
/// elsewhere: → the next day, ↵ edit the selected task, N a new task) and of the system's focus movement, which would
/// take the arrows. (While a field is being typed in, the sheet's Close and Save answer Esc and ⌘↵ themselves.)
struct GoalKeys: UIViewRepresentable {
    struct Key: Hashable, Sendable {
        let input: String
        var command = false

        static let left = Key(input: UIKeyCommand.inputLeftArrow)
        static let right = Key(input: UIKeyCommand.inputRightArrow)
        static let down = Key(input: UIKeyCommand.inputDownArrow)
        static let enter = Key(input: "\r")
        static let space = Key(input: " ")
        static let new = Key(input: "n")
        static let escape = Key(input: UIKeyCommand.inputEscape)
        static let save = Key(input: "\r", command: true)
    }

    let keys: [Key]
    /// Off while something else has the keyboard: a field being typed in, a window over the page.
    let active: Bool
    let press: (Key) -> Void

    func makeUIView(context: Context) -> Responder {
        Responder()
    }

    func updateUIView(_ view: Responder, context: Context) {
        view.keys = keys
        view.press = press
        view.active = active
        if active { view.claim() } else if view.isFirstResponder { view.resignFirstResponder() }
    }

    final class Responder: UIView {
        var keys: [Key] = []
        var press: ((Key) -> Void)?
        var active = true

        override var canBecomeFirstResponder: Bool { active }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            claim()
        }

        /// Takes the keyboard when it should have it: once on screen, and again when typing is over. Never from a field
        /// that has it: one coming up while this waits (a new goal's title) keeps it.
        func claim() {
            guard active, window != nil, !isFirstResponder else { return }
            // After the current update, so a field giving up the keyboard has done so; and again shortly if the screen is
            // still coming up and can't take it yet.
            Task { [weak self] in
                for attempt in 0..<5 {
                    if attempt > 0 { try? await Task.sleep(for: .milliseconds(200)) }
                    guard let self, self.active, self.window != nil, !self.isFirstResponder else { return }
                    if UIResponder.current is UITextInput || self.becomeFirstResponder() { return }
                }
            }
        }

        override var keyCommands: [UIKeyCommand]? {
            guard active else { return [] }
            return keys.map { key in
                let command = UIKeyCommand(input: key.input, modifierFlags: key.command ? .command : [], action: #selector(pressed(_:)))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        @objc private func pressed(_ command: UIKeyCommand) {
            let key = Key(input: command.input ?? "", command: command.modifierFlags.contains(.command))
            guard active, keys.contains(key) else { return }
            press?(key)
        }
    }
}
