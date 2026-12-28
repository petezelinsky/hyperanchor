import SwiftUI

/// The launch screen as the app hands it over: the logo in the middle of the page's color, the same picture in the same place as the
/// system has just shown it. Nothing happens to it: it stands, it fades, and the page is there. Core Animation carries the fade, not the
/// app's own frames, which at a start have much else to do: it runs evenly whatever the page is busy with.
struct LaunchCurtain: UIViewRepresentable {
    /// The page under it is drawn.
    let drawn: Bool

    /// The logo stands so long; it fades, in so long; the page begins to be seen so long after that began; and is there.
    private static let stands = 0.35, goes = 0.2, after = 0.17, fades = 0.28
    /// How long until the page begins to be seen, and until nothing is left of the curtain.
    static let shows = stands + after, time = shows + fades

    func makeUIView(context: Context) -> Curtain { Curtain() }
    func updateUIView(_ curtain: Curtain, context: Context) { if drawn { curtain.open() } }

    final class Curtain: UIView {
        private let paper = UIView(), logo = UIImageView(image: UIImage(named: "LaunchLogo"))
        private var opened = false

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            paper.backgroundColor = UIColor(named: "LaunchBackground")
            paper.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // (Placed by the same rules as in the launch screen, to the same pixel.)
            logo.translatesAutoresizingMaskIntoConstraints = false
            [paper, logo].forEach(addSubview)
            NSLayoutConstraint.activate([logo.centerXAnchor.constraint(equalTo: centerXAnchor), logo.centerYAnchor.constraint(equalTo: centerYAnchor)])
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func open() {
            guard !opened else { return }
            opened = true
            // (By itself, not with whatever else the page is changing just now: its clock starts when it is handed over.)
            RunLoop.main.perform { [self] in
                MainActor.assumeIsolated {
                    fade(logo, at: LaunchCurtain.stands, lasts: LaunchCurtain.goes)
                    fade(paper, at: LaunchCurtain.shows, lasts: LaunchCurtain.fades)
                    CATransaction.flush()
                }
            }
        }

        private func fade(_ view: UIView, at: Double, lasts: Double) {
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue) = (1, 0)
            (fade.beginTime, fade.duration) = (CACurrentMediaTime() + at, lasts)
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            (fade.fillMode, fade.isRemovedOnCompletion) = (.both, false)
            view.layer.add(fade, forKey: "launch")
        }
    }
}
