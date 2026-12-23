import SwiftUI
import XCTest
@testable import Hyperanchor

/// A change made as an event of SwiftUI's own (`animated`): made once, by the time the call returns, with or without a
/// window to take it.
@MainActor
final class AnimatedTests: XCTestCase {
    func testAChangeIsMadeOnceAndGivesItsResult() {
        var made = 0
        XCTAssertEqual(animated(Motion.settle) { made += 1; return "Moved" }, "Moved")
        XCTAssertEqual(made, 1)
        XCTAssertNil(animated(nil) { () -> String? in made += 1; return nil })
        XCTAssertEqual(made, 2)
    }

    func testAChangeWithinAChange() {
        var order: [String] = []
        animated(Motion.settle) {
            order.append("first")
            animated(Motion.settle) { order.append("second") }
            order.append("third")
        }
        XCTAssertEqual(order, ["first", "second", "third"])
    }

    /// With the window on screen, and with two of them (iPad): still once, and at once.
    func testWindowsTakeAChangeOnce() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        var taken = 0
        let windows = (0..<2).map { _ in
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: Color.clear.takesChanges())
            window.isHidden = false
            return window
        }
        defer { windows.forEach { $0.isHidden = true } }
        try await Task.sleep(for: .milliseconds(200))
        for turn in 1...5 {
            animated(Motion.settle) { taken += 1 }
            XCTAssertEqual(taken, turn)
        }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(taken, 5)
    }
}
