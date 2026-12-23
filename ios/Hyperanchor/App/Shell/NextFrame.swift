import UIKit

/// The display's own clock, for what has to follow a frame rather than a guess of how long one takes.
@MainActor
enum NextFrame {
    /// Returns once what was changed just now is on screen, however long it took to draw: at the display's second tick
    /// from here (the first may come before the change is laid out).
    static func drawn() async {
        await withCheckedContinuation { done in
            Ticks(2) { done.resume() }.start()
        }
    }
}

/// Counts the display's ticks, then lets go of itself (a display link keeps its target until it is stopped).
@MainActor
private final class Ticks: NSObject {
    private var left: Int
    private let done: () -> Void

    init(_ count: Int, done: @escaping () -> Void) {
        left = count
        self.done = done
    }

    func start() {
        CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        left -= 1
        guard left <= 0 else { return }
        link.invalidate()
        done()
    }
}
