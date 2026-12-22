import XCTest
@testable import Hyperanchor

/// The text view of the bar's field: whole up to four lines, then four lines that scroll with the cursor in view.
@MainActor
final class ComposerFieldTests: XCTestCase {
    private let width: CGFloat = 240

    private func view(_ title: String, _ size: UIContentSizeCategory = .large) -> TitleTextView {
        let view = TitleTextView()
        view.font = .preferredFont(forTextStyle: .callout, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
        view.text = title
        return view
    }

    /// The height the words need, whatever the field allows.
    private func whole(_ view: UITextView) -> CGFloat {
        view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    func testFourLinesShowWholeAndTheFifthScrolls() {
        for size in [UIContentSizeCategory.extraSmall, .large, .extraExtraExtraLarge] {
            let four = view("A\nB\nC\nD", size)
            let height = four.settle(width: width)
            XCTAssertEqual(height, whole(four), accuracy: 1)
            XCTAssertFalse(four.isScrollEnabled)

            let five = view("A\nB\nC\nD\nE", size)
            XCTAssertEqual(five.settle(width: width), height, accuracy: 1)
            XCTAssertTrue(five.isScrollEnabled)

            // Lines made taller by an emoji are not cut either.
            let emoji = view("A 🥐\nB 🥐\nC 🥐\nD 🥐", size)
            XCTAssertGreaterThanOrEqual(emoji.settle(width: width), whole(emoji))
            XCTAssertFalse(emoji.isScrollEnabled)
        }
    }

    func testTheCursorStaysInViewWhenTheFieldGetsNarrower() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let field = view("Call the plumber about the kitchen sink and the noisy pipes upstairs near the bathroom and ask about the window in room seven")
        window.rootViewController?.view.addSubview(field)
        XCTAssertTrue(field.becomeFirstResponder())
        field.selectedRange = NSRange(location: (field.text as NSString).length, length: 0)

        func lay(_ width: CGFloat) {
            field.frame = CGRect(x: 0, y: 100, width: width, height: field.settle(width: width))
            field.layoutIfNeeded()
        }
        func cursorShows() throws -> Bool {
            let cursor = field.caretRect(for: try XCTUnwrap(field.selectedTextRange).end)
            return cursor.midY > field.bounds.minY && cursor.midY < field.bounds.maxY
        }
        for width: CGFloat in [210, 180, 150] {
            lay(width)
            XCTAssertTrue(field.isScrollEnabled, "\(width) points wide")
            XCTAssertTrue(try cursorShows(), "\(width) points wide")
        }
        // Room for the whole title again: it stands at its beginning.
        lay(600)
        XCTAssertFalse(field.isScrollEnabled)
        XCTAssertEqual(field.contentOffset, .zero)
    }
}
