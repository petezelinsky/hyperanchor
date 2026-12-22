import SwiftUI
import XCTest
@testable import Hyperanchor

/// Where everything in Speak stands (SpeakRoom): nothing over anything else, on every screen.
final class SpeakRoomTests: XCTestCase {
    private func room(_ width: CGFloat, _ height: CGFloat, top: CGFloat, bottom: CGFloat, from left: CGFloat = 0, phone: Bool = true, line: CGFloat = 32) -> SpeakRoom {
        SpeakRoom(window: CGSize(width: width, height: height), insets: EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0),
                  column: left...width, phone: phone, bar: phone ? 56 : 0, line: line)
    }

    private var upright: [SpeakRoom] {
        [room(402, 874, top: 62, bottom: 34), room(440, 956, top: 62, bottom: 34), room(375, 667, top: 20, bottom: 0), room(375, 812, top: 50, bottom: 34),
         room(1194, 834, top: 24, bottom: 20, from: 280, phone: false), room(1024, 1366, top: 24, bottom: 20, from: 280, phone: false)]
    }

    func testInTheWholeWindowEverythingHasItsPlace() {
        for r in upright {
            XCTAssertGreaterThan(r.skyTop, 0)
            XCTAssertGreaterThan(r.wordsUnder, r.skyTop + r.sky, "the words are under the sky")
            XCTAssertGreaterThanOrEqual(r.most, 2, "a sentence has room")
            XCTAssertLessThanOrEqual(r.wordsUnder + CGFloat(r.most) * 32, r.window.height - r.foot - SpeakRoom.button, "and end above the buttons")
            XCTAssertLessThanOrEqual(r.sky, r.window.width - 40)
        }
    }

    func testOverTheListTheRestOfTheWindowIsTheLists() {
        for r in upright {
            XCTAssertTrue(r.tall)
            XCTAssertGreaterThan(r.wordsTop, r.smallTop + r.small)
            XCTAssertGreaterThan(r.reach, r.wordsTop + CGFloat(r.lines) * 32)
            XCTAssertLessThan(r.reach, r.window.height * 0.36, "the list has most of the window")
            // The page's top goes right under what is said, and waits a little under the window's foot before that.
            let top = r.reach - r.gap
            XCTAssertGreaterThanOrEqual(top, 0)
            XCTAssertGreaterThan(top + r.parked, r.window.height)
        }
        XCTAssertEqual(room(375, 667, top: 20, bottom: 0).lines, 2)
        XCTAssertEqual(room(402, 874, top: 62, bottom: 34, line: 54).lines, 1, "very large words leave the list its room")
    }

    func testBesideASidebarEverythingStandsInTheMiddleOfTheList() {
        let pad = room(1194, 834, top: 24, bottom: 20, from: 280, phone: false)
        XCTAssertEqual(pad.middle(over: false), 597)
        XCTAssertEqual(pad.middle(over: true), 737)
        XCTAssertEqual(pad.stars.center.x, 737)
        XCTAssertEqual(pad.width(over: true), 688)
    }

    func testAnIPhoneOnItsSideKeepsItsListWhole() {
        let side = room(874, 402, top: 0, bottom: 21)
        XCTAssertFalse(side.tall)
        XCTAssertEqual(side.reach, 0)
        XCTAssertEqual(side.gap, 0)
        XCTAssertEqual(side.parked, 0)
        XCTAssertEqual(side.lines, 1)
        XCTAssertLessThanOrEqual(side.wordsUnder + CGFloat(side.most) * 32, 402 - side.foot - SpeakRoom.button)
    }
}
