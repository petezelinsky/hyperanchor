import ObjectiveC
import XCTest

/// From iOS 27 on an open context menu never says that its animations have ended, and a test would wait a minute for that before every
/// step it takes in one. While `isOpen` is set, a test waits for the app alone, not for its animations.
enum OpenMenu {
    nonisolated(unsafe) private static var isOpen = false

    @MainActor
    static func act(_ steps: () -> Void) {
        _ = ready
        isOpen = true
        steps()
        isOpen = false
    }

    private static let ready: Void = {
        let name = NSSelectorFromString("_supportsAnimationsIdleNotifications")
        guard let process = NSClassFromString("XCUIApplicationProcess"), let method = class_getInstanceMethod(process, name) else { return }
        typealias Supports = @convention(c) (AnyObject, Selector) -> Bool
        let was = unsafeBitCast(method_getImplementation(method), to: Supports.self)
        let now: @convention(block) (AnyObject) -> Bool = { !isOpen && was($0, name) }
        method_setImplementation(method, imp_implementationWithBlock(now))
    }()
}
