import SwiftUI
import XCTest
@testable import Hyperanchor

/// Where everything on Speak's screen stands (`SpeakRoom`; the web's room.ts): nothing over anything else, on every
/// screen and at every text size.
final class SpeakRoomTests: XCTestCase {
    private func room(_ width: CGFloat, _ height: CGFloat, top: CGFloat, bottom: CGFloat, line: CGFloat = SpeakRoom.line, buttons: CGFloat = SpeakRoom.button) -> SpeakRoom {
        SpeakRoom(window: CGSize(width: width, height: height), insets: EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0),
                  line: line, countLine: SpeakRoom.countLine * line / SpeakRoom.line, buttons: buttons)
    }

    /// An iPhone 17, a Pro Max, an SE, a 13 mini, an iPad on its side and an iPad Pro.
    private let windows: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (402, 874, 62, 34), (440, 956, 62, 34), (375, 667, 20, 0), (375, 812, 50, 34), (1194, 834, 24, 20), (1024, 1366, 24, 20),
    ]

    func testEverythingHasAPlaceOfItsOwn() {
        for (width, height, top, bottom) in windows {
            let r = room(width, height, top: top, bottom: bottom)
            XCTAssertGreaterThanOrEqual(r.skyTop, top + 16)
            XCTAssertLessThanOrEqual(r.sky, width - 40)
            XCTAssertGreaterThan(r.wordsTop, r.skyTop + r.sky, "the words are under the sky")
            XCTAssertGreaterThanOrEqual(r.lines(), 3, "a sentence has room")
            XCTAssertLessThanOrEqual(r.wordsTop + CGFloat(r.lines()) * r.line, height - r.count - SpeakRoom.countLine, "and end above the count")
            XCTAssertGreaterThanOrEqual(r.count, r.buttons + SpeakRoom.button, "which is over the buttons")
            XCTAssertGreaterThanOrEqual(r.buttons, bottom + 12)
        }
    }

    /// The web's own numbers where a phone's screen doesn't need others.
    func testItStandsWhereTheWebHasIt() {
        let r = room(390, 844, top: 47, bottom: 34)
        XCTAssertEqual(r.skyTop, 109.7, accuracy: 0.1)
        XCTAssertEqual(r.sky, 350)
        XCTAssertEqual(r.wordsTop, 484.2, accuracy: 0.1)
        XCTAssertEqual(r.lines(), 4)
        XCTAssertEqual(r.buttons, 66)
        XCTAssertEqual(r.count, 132)
        XCTAssertEqual(room(1180, 820, top: 24, bottom: 20).sky, 364.9, accuracy: 0.1)
    }

    /// What stands in the way takes two lines on a phone: there the oldest words make way for it only where they have to.
    func testAMessageOfTwoLinesHasItsRoom() {
        XCTAssertEqual(room(375, 667, top: 20, bottom: 0).lines(), 3)
        XCTAssertEqual(room(375, 667, top: 20, bottom: 0).lines(over: 36), 2)
        XCTAssertEqual(room(390, 844, top: 47, bottom: 34).lines(over: 36), 4)
    }

    func testOnAnIPhoneOnItsSideItStandsCloser() {
        let r = room(844, 390, top: 0, bottom: 21)
        XCTAssertEqual(r.buttons, 33)
        XCTAssertGreaterThanOrEqual(r.sky, 110)
        XCTAssertGreaterThanOrEqual(r.lines(), 2)
        XCTAssertLessThanOrEqual(r.wordsTop + CGFloat(r.lines()) * r.line, 390 - r.count - SpeakRoom.countLine)
    }

    func testLargeWordsTakeTheirRoomFromTheSky() {
        for (width, height, top, bottom) in windows {
            // (one button under the other)
            let r = room(width, height, top: top, bottom: bottom, line: 68, buttons: 110)
            XCTAssertGreaterThanOrEqual(r.sky, 110)
            XCTAssertGreaterThanOrEqual(r.lines(), 1)
            XCTAssertLessThanOrEqual(r.wordsTop + r.words, height - r.count - 42, "they end above the count all the same")
        }
    }
}
