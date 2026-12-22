import SwiftUI
import XCTest
@testable import Hyperanchor

/// Speak your tasks: the language guess, how long listening runs, the sky, the meter, the words and what is said about them.
final class VoiceTests: XCTestCase {
    // MARK: Spoken language

    /// The expected values are what the web's `guessLanguage` (src/components/voice/dictation.ts) answers for the same
    /// samples and languages.
    func testLanguageIsGuessedLikeTheWeb() {
        let cases: [([String], [String], String)] = [
            (["Call the bank", "Buy oat milk", "Book the flights"], ["en-US"], "en-US"),
            (["Позвонить в банк", "Купить молоко"], ["en-US", "ru-RU"], "ru-RU"),
            (["Позвонить в банк", "Купить молоко"], ["en-US"], "ru-RU"),
            (["Зустріч із лікарем", "Купити хліб"], ["en-US"], "uk-UA"),
            (["Зустріч із лікарем", "Купити хліб", "Съесть ещё"], ["en-US"], "ru-RU"),
            (["銀行に電話する", "牛乳を買う", "友達にメールを送る"], ["en-US"], "en-US"),
            (["東京駅で会議資料を印刷", "新幹線予約"], ["en-US"], "ja-JP"),
            (["给银行打电话", "买牛奶和面包"], ["en-US"], "zh-CN"),
            (["Hi"], ["ru"], "ru-RU"),
            (["Позвонить", "Call the bank today"], ["de-DE"], "de-DE"),
            ([], [], "en-US"),
            (["Позвонить в банк", "Купить молоко"], ["uk-UA", "en-US"], "uk-UA"),
            (["Kup mleko i chleb", "Zadzwoń do banku"], ["pl-PL", "ru-RU"], "pl-PL"),
            (["Позвонить в банк", "Купить молоко"], ["en-GB", "ru-US"], "ru-US"),
            (["Позвонить в банк", "Купить молоко"], ["en", "ru"], "ru-RU"),
        ]
        for (sample, preferred, expected) in cases {
            XCTAssertEqual(SpokenLanguage.guess(sample: sample, preferred: preferred), expected, "\(sample) \(preferred)")
        }
    }

    func testAPickedLanguageIsABareCodeForTheDevice() {
        XCTAssertNil(SpokenLanguage.picked(nil))
        XCTAssertNil(SpokenLanguage.picked(""))
        XCTAssertEqual(SpokenLanguage.picked("ru"), "ru")
        XCTAssertEqual(SpokenLanguage.picked("ru-RU"), "ru")
        XCTAssertEqual(SpokenLanguage.picked("zh-Hans-CN"), "zh")
        XCTAssertNil(SpokenLanguage.picked("auto-detect"))
        XCTAssertEqual(SpokenLanguage.withRegion("uk"), "uk-UA")
        XCTAssertEqual(SpokenLanguage.withRegion("pt-PT"), "pt-PT")
        XCTAssertEqual(SpokenLanguage.withRegion("xx"), "xx")
    }

    /// The server hears the language itself; what it gets is the latest task titles (the web's `X-Transcribe-Context`).
    func testTheSpeechModelGetsTheLatestTitlesNotALanguage() {
        let titles = (1...20).map { "Task \($0)" }
        XCTAssertEqual(SpokenLanguage.context(titles), (1...12).map { "Task \($0)" }.joined(separator: ". "))
        XCTAssertEqual(SpokenLanguage.context([]), "")
        XCTAssertEqual(SpokenLanguage.context([String(repeating: "a", count: 500)]).count, 400)
        // As encodeURIComponent writes it, so the header stays ASCII and the server's decodeURIComponent reads it back.
        XCTAssertEqual("Купить milk, 2×".addingPercentEncoding(withAllowedCharacters: .uriComponent),
                       "%D0%9A%D1%83%D0%BF%D0%B8%D1%82%D1%8C%20milk%2C%202%C3%97")
        XCTAssertEqual("a-b_c.d!e~f*g'h(i)".addingPercentEncoding(withAllowedCharacters: .uriComponent), "a-b_c.d!e~f*g'h(i)")
    }

    // MARK: How long listening runs

    /// src/lib/allowance.ts: 2,100 tokens and 30 a second; a minute at most; under five seconds nothing starts.
    func testHowLongTodaysTokensLetSomeoneSpeak() {
        XCTAssertEqual(Speaking.seconds(left: 15_000), 60)
        XCTAssertEqual(Speaking.seconds(left: 2_100 + 30 * 20), 20)
        XCTAssertEqual(Speaking.seconds(left: 2_100 + 29), 0)
        XCTAssertEqual(Speaking.seconds(left: 0), 0)
        XCTAssertEqual(Speaking.seconds(left: -500), 0)
        XCTAssertLessThan(Speaking.seconds(left: 2_100 + 30 * 4), Speaking.least)
        XCTAssertEqual(Speaking.remaining(cap: 60, elapsed: 50.2), 10)
        XCTAssertTrue(Speaking.countingDown(cap: 60, elapsed: 50.2))
        XCTAssertFalse(Speaking.countingDown(cap: 60, elapsed: 49))
        XCTAssertEqual(Speaking.remaining(cap: 60, elapsed: 60), 1, "never under one while it listens")
    }

    /// The day's tokens start over at midnight UTC.
    func testSpeakingIsBackAtMidnightUTC() {
        let now = ISO8601DateFormatter().date(from: "2026-12-16T22:30:00Z")!
        XCTAssertEqual(Speaking.resets(after: now), ISO8601DateFormatter().date(from: "2026-12-17T00:00:00Z")!)
    }

    // MARK: The sky

    /// Draws `seconds` of the sky at 30 frames a second into a small canvas; whether it ended still.
    @MainActor
    private func run(_ sky: SkyEngine, from start: Date, seconds: Double) -> Date {
        var now = start
        for _ in 0..<Int(seconds * 30) {
            now += 1.0 / 30
            let at = now
            _ = ImageRenderer(content: Canvas { context, size in sky.frame(at: at, size: size, in: &context) }
                .frame(width: 96, height: 96)).cgImage
        }
        return now
    }

    /// The web's engine sleeps at rest: once it has opened and nothing new comes for a while, the twinkle slows to a stop
    /// and no frame needs drawing; a voice wakes it, and it never sleeps while it listens.
    @MainActor
    func testTheSkySleepsAtRestAndWakesForAVoice() {
        let sky = SkyEngine()
        var now = Date(timeIntervalSinceReferenceDate: 0)
        var twinkled = false
        for _ in 0..<15 {
            XCTAssertFalse(sky.settled && !twinkled, "it twinkles before it sleeps")
            now = run(sky, from: now, seconds: 1)
            twinkled = twinkled || sky.twinkling
        }
        XCTAssertTrue(twinkled, "at rest the stars twinkle for a while")
        XCTAssertTrue(sky.settled, "after a while at rest with nothing new it holds still")
        sky.listen = { SkyMath.murmur(0.1) }
        sky.set(mode: .voice)
        now = run(sky, from: now, seconds: 15)
        XCTAssertFalse(sky.settled, "listening, it never sleeps")
        sky.set(mode: .off)
        _ = run(sky, from: now, seconds: 3)
        XCTAssertTrue(sky.settled, "off: gray and still")
    }

    /// With Reduce Motion nothing twinkles: at rest it is still as soon as it has opened.
    @MainActor
    func testWithReduceMotionTheSkyIsStillAtRest() {
        let sky = SkyEngine()
        sky.slow = true
        _ = run(sky, from: Date(timeIntervalSinceReferenceDate: 0), seconds: 1.5)
        XCTAssertTrue(sky.settled)
        XCTAssertFalse(sky.twinkling)
    }

    // MARK: The meter

    func testSilenceMovesNothingAndAVoiceFillsTheRange() {
        var meter = LevelNormalizer()
        let quiet = meter.read(rms: 0, raw: SIMD16(repeating: 0.3), dt: 1 / 60)
        XCTAssertEqual(quiet.level, 0)
        XCTAssertEqual(quiet.bands, .zero, "the hiss of an open microphone moves nothing")
        XCTAssertFalse(meter.live)
        var loud = Heard.silence
        for _ in 0..<30 { loud = meter.read(rms: 0.2, raw: SIMD16(repeating: 0.5), dt: 1 / 60) }
        XCTAssertTrue(meter.live)
        XCTAssertGreaterThan(loud.level, 0.9)
        XCTAssertEqual(loud.bands[0], 1, accuracy: 0.001, "the loudest band so far is the top")
    }

    func testTheMeterHearsWhereASoundIs() throws {
        let rate = 48_000.0
        let analyzer = try XCTUnwrap(SpectrumAnalyzer(sampleRate: rate))
        let edges = SpectrumAnalyzer.bandEdges(sampleRate: rate)
        XCTAssertEqual(edges.count, 17)
        XCTAssertEqual(edges.first, 4)
        XCTAssertEqual(edges.last, 213)
        XCTAssertEqual(edges, edges.sorted())

        // A 1 kHz tone lands in the band that covers 1 kHz (FFT bin 42.7 at 48 kHz).
        let tone = (0..<9600).map { Float(0.5 * sin(2 * .pi * 1000 * Double($0) / rate)) }
        var last = Heard.silence
        var readings = 0
        tone.withUnsafeBufferPointer { samples in
            analyzer.feed(samples.baseAddress!, count: samples.count) { _, heard in
                last = heard
                readings += 1
            }
        }
        XCTAssertEqual(readings, 9600 / SpectrumAnalyzer.hop)
        let band = try XCTUnwrap(edges.indices.dropLast().first { edges[$0] <= 42 && 42 < edges[$0 + 1] })
        let loudest = (0..<16).max { last.bands[$0] < last.bands[$1] }
        XCTAssertEqual(loudest, band)
        XCTAssertGreaterThan(last.level, 0.5)
        XCTAssertTrue(analyzer.live)
    }

    // MARK: The words

    /// The words shown while the server listens: the language the tasks are written in, as the device reads them.
    func testTheWordsShowInTheLanguageTheTasksAreWrittenIn() {
        let polish = ["Zadzwonić do banku w sprawie kredytu", "Kupić mleko owsiane i chleb", "Umówić wizytę u dentysty na piątek"]
        XCTAssertEqual(SpokenLanguage.shown(sample: polish, preferred: ["en-US"], guess: "en-US"), "pl-PL",
                       "Polish tasks on an English phone: the script alone can't tell")
        XCTAssertEqual(SpokenLanguage.shown(sample: polish, preferred: ["en-GB", "pl"], guess: "en-GB"), "pl-PL")
        let english = ["Call the bank about the mortgage", "Buy oat milk and bread", "Book the dentist for Friday"]
        XCTAssertEqual(SpokenLanguage.shown(sample: english, preferred: ["en-GB", "ru-RU"], guess: "en-GB"), "en-GB",
                       "the device's own variant of the language")
        XCTAssertEqual(SpokenLanguage.shown(sample: ["Ok"], preferred: ["ru-RU"], guess: "ru-RU"), "ru-RU", "too little to go by")
        XCTAssertEqual(SpokenLanguage.shown(sample: [], preferred: ["en-US"], guess: "en-US"), "en-US")
    }

    /// A recognizer that starts its text over after a pause loses nothing that was shown.
    func testARecognizerStartingOverIsToldFromACorrection() {
        let before = "Tomorrow call the dentist about the crown"
        XCTAssertTrue(LiveWords.startedOver(before: before, now: "And"))
        XCTAssertTrue(LiveWords.startedOver(before: before, now: "And buy oat milk"))
        XCTAssertFalse(LiveWords.startedOver(before: before, now: "Tomorrow call the dentist about the crown and"), "more words")
        XCTAssertFalse(LiveWords.startedOver(before: before, now: "Tomorrow call the dentist about the crowd"), "a correction")
        XCTAssertFalse(LiveWords.startedOver(before: before, now: "Tomorrow call"), "how it began")
        XCTAssertFalse(LiveWords.startedOver(before: "Call", now: "A"), "too little was there")
    }

    // MARK: What is offered and said

    func testSpeakingIsOfferedUnlessTheServerSaysNo() {
        let features = { (voice: Bool) in Usage(today: .init(used: 0, left: 10_000, limit: 10_000), features: .init(voice: voice, transcribe: true, summary: true)) }
        XCTAssertTrue(SpeakButton.isOffered(usage: nil))
        XCTAssertTrue(SpeakButton.isOffered(usage: Usage(today: .init(used: 0, left: 1, limit: 1), features: nil)))
        XCTAssertTrue(SpeakButton.isOffered(usage: features(true)))
        XCTAssertFalse(SpeakButton.isOffered(usage: features(false)))
    }

    func testWhatStandsInTheWayIsSaidInWords() {
        XCTAssertEqual(VoiceCopy.sorting(.busy), "The sorter is busy right now.")
        XCTAssertEqual(VoiceCopy.sorting(.limit), VoiceCopy.limit)
        XCTAssertEqual(VoiceCopy.sorting(.offline), "You’re offline. What you said is kept: try again when you’re back.")
        XCTAssertEqual(VoiceCopy.stopped(.silence), "Nothing was heard. Try again a little closer to the microphone.")
        XCTAssertEqual(VoiceCopy.nothing(refused: false, silent: false), "No tasks in that. Say what you need to do, and when.")
        XCTAssertEqual(VoiceCopy.nothing(refused: false, silent: true), VoiceCopy.stopped(.silence))
        XCTAssertEqual(VoiceCopy.nothing(refused: true, silent: true), VoiceCopy.sorting(.refused))
    }
}
