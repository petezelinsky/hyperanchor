import SwiftUI
import XCTest
@testable import Hyperanchor

/// A task said just now comes out of the stars (Arrivals): every star lands on a letter, and then it is over.
final class ArrivalsTests: XCTestCase {
    private let title = CGRect(x: 58, y: 300, width: 220, height: 20)
    private let sky = SkyCircle(center: CGPoint(x: 201, y: 135), radius: 73)
    private let font = UIFont.preferredFont(forTextStyle: .callout)

    func testTheStarsFindTheLetters() {
        let points = Letters.points("Call the dentist about the crown", font: font, in: title.size)
        XCTAssertFalse(points.isEmpty)
        XCTAssertLessThanOrEqual(points.count, FallingStar.most)
        XCTAssertTrue(points.allSatisfy { CGRect(origin: .zero, size: title.size).contains($0) })
        XCTAssertEqual(points.map(\.x), points.map(\.x).sorted(), "first word to last")
        // One short word: ink only where it stands.
        let short = Letters.points("Call", font: font, in: title.size)
        XCTAssertLessThan(short.last!.x, 40)
        XCTAssertTrue(Letters.points("", font: font, in: title.size).isEmpty)
        XCTAssertTrue(Letters.points("Call", font: font, in: .zero).isEmpty)
    }

    func testEveryStarComesOutOfTheSkyAndLandsOnItsLetter() {
        let letters = Letters.points("Buy oat milk", font: font, in: title.size)
        let stars = FallingStar.fall(on: letters, of: title, from: sky, placed: false)
        XCTAssertEqual(stars.map(\.to), letters)
        // The list has moved up 40 points meanwhile: they land where the title is.
        let corner = CGPoint(x: title.minX, y: title.minY - 40)
        for star in stars {
            XCTAssertLessThanOrEqual(hypot(star.from.x - sky.center.x, star.from.y - sky.center.y), sky.radius)
            XCTAssertNil(star.at(star.leaves - 0.01, over: corner), "not to be seen before it leaves")
            let landed = star.at(star.leaves + star.life, over: corner)
            XCTAssertEqual(landed?.x ?? 0, corner.x + star.to.x, accuracy: 0.001)
            XCTAssertEqual(landed?.y ?? 0, corner.y + star.to.y, accuracy: 0.001)
            XCTAssertNil(star.at(0.66, over: corner), "gone once the letters are there")
        }
    }

    func testTheLineThatKeptThePlaceGoesOut() {
        let letters = Letters.points("Buy oat milk", font: font, in: title.size)
        let stars = FallingStar.fall(on: letters, of: title, from: sky, placed: true)
        let line = stars.dropFirst(letters.count)
        XCTAssertEqual(line.count, 75)
        XCTAssertTrue(line.allSatisfy { $0.at(0, over: title.origin) != nil }, "it is there at first")
        XCTAssertTrue(line.allSatisfy { $0.at(0.21, over: title.origin) == nil })
        // With the sky gone, the letters' own stars gather from that line.
        let gathering = FallingStar.fall(on: letters, of: title, from: nil, placed: true)
        XCTAssertEqual(gathering.count, letters.count)
        XCTAssertTrue(gathering.allSatisfy { abs($0.from.y - title.midY) <= 16 && $0.at(0, over: title.origin) != nil })
    }

    @MainActor
    func testATaskIsArrivingOnlyForAMoment() async throws {
        let arrivals = Arrivals()
        arrivals.begin("a", .focuses(title: true, day: false))
        XCTAssertNotNil(arrivals.tasks["a"])
        XCTAssertTrue(arrivals.falling.isEmpty, "nothing falls for a change")
        arrivals.begin("b", .falls(from: sky, placed: true))
        arrivals.tasks["b"]?.stands(at: title, "Buy oat milk", font: font)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(arrivals.falling.count, 1)
        XCTAssertEqual(arrivals.tasks["b"]?.shown, true)
        try await Task.sleep(for: .milliseconds(1100))
        XCTAssertTrue(arrivals.tasks.isEmpty)
        XCTAssertTrue(arrivals.falling.isEmpty, "the layer over the page is gone")
    }
}
