import SwiftUI
import XCTest
@testable import Hyperanchor

/// The sky becomes the new tasks (`Arrivals`; the web's arrival.ts): every star leaves from where it stood and settles on
/// a letter, nothing crosses on the way, and then it is over.
@MainActor
final class ArrivalsTests: XCTestCase {
    private let font = UIFont.preferredFont(forTextStyle: .callout)
    private let size = CGSize(width: 220, height: 20)

    /// A sky of stars in a grid, brightest in its middle.
    private var sky: [SkyEngine.Dot] {
        (0..<900).map { i in
            let (x, y) = (Double(i % 30), Double(i / 30))
            return SkyEngine.Dot(x: 60 + x * 9, y: 110 + y * 9, r: 1.2, a: max(0, 1 - hypot(x - 15, y - 15) / 22))
        }
    }

    func testTheLettersAreFound() {
        let points = Letters.points("Call the dentist about the crown", font: font, in: size)
        XCTAssertGreaterThan(points.count, 300)
        XCTAssertTrue(points.allSatisfy { CGRect(origin: .zero, size: size).contains($0) })
        // One short word: ink only where it stands.
        XCTAssertLessThan(Letters.points("Call", font: font, in: size).map(\.x).max()!, 40)
        XCTAssertTrue(Letters.points("", font: font, in: size).isEmpty)
        XCTAssertTrue(Letters.points("Call", font: font, in: .zero).isEmpty)
    }

    func testEveryStarLeavesFromWhereItStoodAndSettlesOnALetter() {
        let letters = ["Call the dentist about the crown", "Buy oat milk"].map { Letters.points($0, font: font, in: size) }
        let corners = [CGPoint(x: 58, y: 160), CGPoint(x: 58, y: 208)]
        let sky = sky
        let stars = FlyingStar.deal(sky, to: letters, at: corners)
        XCTAssertGreaterThanOrEqual(stars.count, sky.count)
        for (star, dot) in zip(stars, sky) {
            XCTAssertEqual([star.x, star.y, star.r], [dot.x, dot.y, dot.r])
            guard dot.a > 0.01 else { continue }
            let first = star.at(0, corners: corners)
            XCTAssertEqual(first?.x ?? 0, dot.x, accuracy: 0.001)
            XCTAssertEqual(first?.a ?? 0, dot.a, accuracy: 0.001, "as bright as the sky had it")
        }
        // The list has moved up 40 points meanwhile: they land where the titles are.
        let now = corners.map { CGPoint(x: $0.x, y: $0.y - 40) }
        let going = stars.filter { $0.to != nil }
        XCTAssertGreaterThan(going.count, 400)
        for star in going {
            let there = star.at(star.leaves + star.life, corners: now)
            XCTAssertEqual(there?.x ?? 0, now[star.to!].x + star.tx, accuracy: 0.001)
            XCTAssertEqual(there?.y ?? 0, now[star.to!].y + star.ty, accuracy: 0.001)
            XCTAssertTrue(letters[star.to!].contains { $0.x == star.tx && $0.y == star.ty })
        }
        XCTAssertTrue(stars.allSatisfy { $0.at($0.over + 0.01, corners: now) == nil }, "gone once the letters are there")
        XCTAssertTrue(going.allSatisfy { $0.at(1, corners: [nil, nil]) == nil }, "and with a row that has gone")
    }

    /// The upper stars go to the first task, the left ones to its first letters.
    func testNothingCrossesOnTheWay() {
        let letters = ["Call the dentist", "Buy oat milk", "Book the flights"].map { Letters.points($0, font: font, in: size) }
        let corners = (0..<3).map { CGPoint(x: 58.0, y: 160 + 48.0 * Double($0)) }
        let going = FlyingStar.deal(sky, to: letters, at: corners).filter { $0.to != nil }
        let rows = (0..<3).map { row in going.filter { $0.to == row } }
        XCTAssertLessThanOrEqual(rows[0].map(\.y).max()!, rows[1].map(\.y).min()!)
        XCTAssertLessThanOrEqual(rows[1].map(\.y).max()!, rows[2].map(\.y).min()!)
        for row in rows {
            let ordered = row.sorted { ($0.tx, $0.x) < ($1.tx, $1.x) }
            XCTAssertTrue(zip(ordered, ordered.dropFirst()).allSatisfy { $0.x <= $1.x || $0.tx == $1.tx })
        }
        // Each task a little after the one above it, all of them within a sixth of a second however many there are.
        XCTAssertLessThan(FlyingStar.words(row: 0, step: FlyingStar.step(rows: 3)), FlyingStar.words(row: 2, step: FlyingStar.step(rows: 3)))
        XCTAssertEqual(FlyingStar.step(rows: 20) * 19, 0.166, accuracy: 0.001)
    }

    func testAFewStarsAreEnoughForManyLettersAndManyLettersForTheirMost() {
        let one = [Letters.points("Call the dentist about the crown", font: font, in: size)]
        let few = FlyingStar.deal(Array(sky.filter { $0.a > 0.5 }.prefix(40)), to: one, at: [.zero])
        XCTAssertGreaterThan(few.count { $0.to != nil }, 300, "more come out of the ones there are")
        let many = FlyingStar.deal(sky, to: Array(repeating: one[0], count: 20), at: Array(repeating: .zero, count: 20))
        XCTAssertLessThan(many.count { $0.to != nil }, 3100)
        XCTAssertTrue(FlyingStar.deal([], to: one, at: [.zero]).isEmpty)
    }

    func testATitleWaitsForTheStarsAndIsThereWithoutThem() async {
        let arrivals = Arrivals()
        arrivals.wait(for: "a")
        arrivals.wait(for: "b")
        let title = arrivals.tasks["a"]!.title
        title.words = "Buy oat milk"
        title.frame = CGRect(origin: CGPoint(x: 58, y: 160), size: size)
        // (the other one is out of sight)
        let titles = await arrivals.letters(of: ["a", "b"])
        XCTAssertEqual(titles.count, 1)
        let lasts = arrivals.land(on: titles, from: sky)
        XCTAssertGreaterThan(lasts, 0.5)
        XCTAssertLessThan(lasts, 1.3)
        XCTAssertNotNil(arrivals.flight)
        XCTAssertEqual(arrivals.tasks["a"]?.shown, true)
        XCTAssertNil(arrivals.tasks["b"], "it is simply there")
        arrivals.come("c")
        arrivals.landed()
        XCTAssertNil(arrivals.flight)
        XCTAssertEqual(Array(arrivals.tasks.keys), ["c"], "one that came meanwhile goes on")
        XCTAssertEqual(arrivals.land(on: [], from: sky), 0)
        // It is over by itself.
        for _ in 0..<600 where !arrivals.tasks.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(arrivals.tasks.isEmpty)
    }

    func testATitleUnderTheBarGetsNoStars() async {
        let arrivals = Arrivals()
        arrivals.floor = 600
        for (id, y) in [("seen", 560.0), ("under", 620.0), ("above", -40.0)] {
            arrivals.wait(for: id)
            arrivals.tasks[id]!.title.words = "Buy oat milk"
            arrivals.tasks[id]!.title.frame = CGRect(origin: CGPoint(x: 58, y: y), size: size)
        }
        let titles = await arrivals.letters(of: ["above", "seen", "under"])
        XCTAssertEqual(titles.map(\.frame?.minY), [560])
    }
}
