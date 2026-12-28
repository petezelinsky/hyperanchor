import QuartzCore
import UIKit

/// Calls back once a frame, as often as the screen draws, until it is stopped.
@MainActor
final class FrameClock: NSObject {
    private var link: CADisplayLink?
    private let tick: (CFTimeInterval) -> Void
    /// A frame that takes long (a sheet starts to go, many words are set) is waited for: the move goes on from where it was
    /// instead of leaping over what it missed.
    private var last: CFTimeInterval?
    private var waited = 0.0

    init(_ tick: @escaping (CFTimeInterval) -> Void) {
        self.tick = tick
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        if let last { waited += max(0, now - last - 1 / 30) }
        last = now
        tick(now - waited)
    }
}
