import XCTest
@testable import Hyperanchor

/// The caption under the sky (`WordSetting`): words set as a paragraph, so that a line can glide as one.
final class SpokenWordsTests: XCTestCase {
    /// Every letter ten points wide.
    private func lines(_ words: String, width: CGFloat) -> [WordSetting.Line] {
        WordSetting.lines(of: words.split(separator: " ").map(String.init), width: width) { CGFloat($0.count) * 10 }
    }

    private func texts(_ lines: [WordSetting.Line]) -> [String] { lines.map { $0.places.map(\.text).joined(separator: " ") } }

    func testWordsFillALineThenStartTheNext() {
        let set = lines("call the dentist about the crown", width: 160)
        XCTAssertEqual(texts(set), ["call the dentist", "about the crown"])
        XCTAssertEqual(set.map(\.index), [0, 1])
        XCTAssertEqual(set[0].width, 160)
        XCTAssertEqual(set[0].places.map(\.x), [0, 50, 90])
        XCTAssertEqual(set[1].places.map(\.at), [3, 4, 5])
        // One more word changes nothing that is there already.
        XCTAssertEqual(Array(lines("call the dentist about the crown tomorrow", width: 160).prefix(2)), set)
        XCTAssertTrue(lines("", width: 160).isEmpty)
        XCTAssertTrue(lines("call", width: 0).isEmpty, "nothing before it is known how wide it is")
    }

    func testAWordWiderThanTheLineGoesOnOnTheNext() {
        let set = lines("call 今日は歯医者に電話してから牛乳を買う ok", width: 100)
        XCTAssertEqual(texts(set), ["call", "今日は歯医者に電話し", "てから牛乳を買う", "ok"])
        XCTAssertEqual(set.flatMap(\.places).map(\.at), [0, 1, 1, 2])
        XCTAssertEqual(set.flatMap(\.places).map(\.part), [0, 0, 1, 0])
        XCTAssertTrue(set.allSatisfy { $0.width <= 100 })
    }

    func testHebrewAndArabicReadFromTheRight() {
        let set = lines("להתקשר לאמא מחר", width: 400)
        XCTAssertEqual(set[0].places.map(\.x), [90, 40, 0])
        XCTAssertEqual(set[0].width, 150)
    }
}
