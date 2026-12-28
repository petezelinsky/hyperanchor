import SwiftUI
import UIKit

/// A page's own keys on a hardware keyboard (iPad), as the web's page has them. While nothing is being typed, a small
/// UIKit responder holds them, ahead of the app's own key commands (which mean other things elsewhere: → the next day, ↵
/// edit the selected task, N a new task, ↑ ↓ select a task) and of the system's focus movement, which would take the
/// arrows. Goals: ← → ↑ ↓ through the cards and the tiles, ↵ (or Space) opens the one the keyboard is on, N a new goal;
/// on a goal open, ↓ what was done, Esc closes it and ⌘↵ saves it (while a field is being typed in, the sheet's Close and
/// Save answer those themselves). Roadmap: ↑ ↓ from goal to goal, ↵ opens the one you are on the way to, + and − come nearer
/// and go further off, 0 shows all of it.
struct PageKeys: UIViewRepresentable {
    struct Key: Hashable, Sendable {
        let input: String
        var command = false
        var shift = false

        static let left = Key(input: UIKeyCommand.inputLeftArrow)
        static let right = Key(input: UIKeyCommand.inputRightArrow)
        static let up = Key(input: UIKeyCommand.inputUpArrow)
        static let down = Key(input: UIKeyCommand.inputDownArrow)
        static let enter = Key(input: "\r")
        static let space = Key(input: " ")
        static let new = Key(input: "n")
        static let escape = Key(input: UIKeyCommand.inputEscape)
        static let save = Key(input: "\r", command: true)
        /// The web's + and = (one key on most keyboards, with Shift or without), − and 0.
        static let plus = Key(input: "+", shift: true)
        static let plainPlus = Key(input: "+")
        static let equals = Key(input: "=")
        static let minus = Key(input: "-")
        static let zero = Key(input: "0")
        static let home = Key(input: UIKeyCommand.inputHome)
    }

    let keys: [Key]
    /// Off while something else has the keyboard: a field being typed in, a window over the page.
    let active: Bool
    /// It lies over a page with keys of its own (Speak): that one gets them back once this is over, and not before.
    var holds = false
    let press: (Key) -> Void

    func makeUIView(context: Context) -> Responder {
        Responder()
    }

    func updateUIView(_ view: Responder, context: Context) {
        view.keys = keys
        view.press = press
        view.active = active
        view.holds = holds
        if active { view.claim() } else { view.release() }
    }

    final class Responder: UIView {
        var keys: [Key] = []
        var press: ((Key) -> Void)?
        var active = true
        var holds = false
        /// What had the keyboard before this did (`holds`).
        private weak var before: UIResponder?

        override var canBecomeFirstResponder: Bool { active }
        override var canResignFirstResponder: Bool { !(active && holds) }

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
                    let current = UIResponder.current
                    if current is UITextInput { return }
                    if self.becomeFirstResponder() {
                        self.before = self.holds ? current : nil
                        return
                    }
                }
            }
        }

        /// Lets go of the keyboard: whatever had it before gets it back. After the current update: UIKit looks for what is
        /// under the pointer as the keyboard changes hands, which asks SwiftUI for the very views it is in the middle of
        /// updating (a cycle, and the sheet that was to come up with it sometimes didn't).
        func release() {
            guard isFirstResponder else { return }
            Task { [weak self] in
                guard let self, !self.active, self.isFirstResponder else { return }
                if self.before?.becomeFirstResponder() != true { self.resignFirstResponder() }
                self.before = nil
            }
        }

        override var keyCommands: [UIKeyCommand]? {
            guard active else { return [] }
            return keys.map { key in
                var flags: UIKeyModifierFlags = []
                if key.command { flags.insert(.command) }
                if key.shift { flags.insert(.shift) }
                let command = UIKeyCommand(input: key.input, modifierFlags: flags, action: #selector(pressed(_:)))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        @objc private func pressed(_ command: UIKeyCommand) {
            let key = Key(input: command.input ?? "", command: command.modifierFlags.contains(.command),
                          shift: command.modifierFlags.contains(.shift))
            guard active, keys.contains(key) else { return }
            press?(key)
        }
    }
}
