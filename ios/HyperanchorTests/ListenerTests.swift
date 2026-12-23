import AVFoundation
import XCTest
@testable import Hyperanchor

/// Where a phrase ends and when listening does (`Pauses`; `watch` in src/components/voice/recorder.ts).
final class PausesTests: XCTestCase {
    private var pauses = Pauses(started: 0)
    private var now = 0.0

    override func setUp() {
        pauses = Pauses(started: 0)
        now = 0
    }

    /// `seconds` of a level, looked at every 50 ms; everything the looks came to.
    private func hear(_ level: Float, _ seconds: Double) -> [Pauses.Step] {
        (0..<Int((seconds / 0.05).rounded())).compactMap { _ in
            now += 0.05
            let step = pauses.look(Array(repeating: Level(level: level, seconds: 0.01), count: 5), live: true, now: now)
            return step == Pauses.Step() ? nil : step
        }
    }
    private func say(_ seconds: Double) -> [Pauses.Step] { hear(0.5, seconds) }
    private func pause(_ seconds: Double) -> [Pauses.Step] { hear(0, seconds) }

    func testAPauseEndsAPhrase() {
        XCTAssertEqual(say(2), [.init(speaking: true)])
        XCTAssertTrue(pauses.saying)
        XCTAssertEqual(pause(0.4), [])
        let cut = pause(0.1).compactMap(\.cut)
        XCTAssertEqual(cut.count, 1)
        XCTAssertEqual(cut[0].voice, 2, accuracy: 0.001)
        // In the middle of the pause: the next phrase has a little silence in front of it.
        XCTAssertEqual(cut[0].before, 0.225, accuracy: 0.011)
        XCTAssertFalse(pauses.saying)
        // And only once.
        XCTAssertTrue(pause(3).allSatisfy { $0.cut == nil })
        _ = say(2)
        XCTAssertEqual(pause(0.5).compactMap(\.cut).count, 1)
    }

    func testTheMoreWasSaidTheShorterThePauseThatEndsIt() {
        for (said, needed) in [(0.4, 0.9), (2, 0.45), (8, 0.3), (20, 0.18)] {
            pauses = Pauses(started: now)
            _ = say(said)
            XCTAssertTrue(pause(needed - 0.05).allSatisfy { $0.cut == nil }, "\(said) s")
            XCTAssertEqual(pause(0.1).compactMap(\.cut).count, 1, "\(said) s")
        }
    }

    func testACoughIsNoPhrase() {
        _ = say(0.1)
        XCTAssertTrue(pause(5).allSatisfy { $0.cut == nil && $0.stop == nil })
        // The long silence with it is left out in front of what is said next.
        let kept = say(1).compactMap(\.keep)
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(kept[0], 0.6 + 0.05, accuracy: 0.011)
        XCTAssertEqual(pause(1).compactMap(\.cut).first?.voice ?? 0, 1, accuracy: 0.001)
    }

    func testAShortSilenceInFrontIsKept() {
        XCTAssertTrue(pause(2).isEmpty)
        XCTAssertTrue(say(1).allSatisfy { $0.keep == nil })
    }

    func testAVoiceIsHeardOverItsOwnPauses() {
        XCTAssertEqual(say(1), [.init(speaking: true)])
        // Between words the level falls, and that is no pause yet.
        XCTAssertEqual(pause(0.3), [])
        XCTAssertEqual(say(1), [])
        XCTAssertEqual(pause(1).compactMap(\.speaking), [false])
        // A quiet moment counts as a voice only while one is heard.
        XCTAssertEqual(hear(0.1, 1).compactMap(\.speaking), [])
        _ = say(0.5)
        XCTAssertTrue(hear(0.1, 2).allSatisfy { $0.speaking == nil && $0.cut == nil })
    }

    func testListeningEndsAfterALongSilence() {
        // Nothing said at all: fifteen seconds.
        XCTAssertTrue(pause(14.9).allSatisfy { $0.stop == nil })
        XCTAssertEqual(pause(0.3).first?.stop, .silence)
        // Once something was said: ten; a pause to think never ends it.
        setUp()
        _ = say(1)
        XCTAssertTrue(pause(9.9).allSatisfy { $0.stop == nil })
        XCTAssertEqual(pause(0.3).first?.stop, .silence)
    }

    func testHowLongTheSilenceStillHas() {
        // Not before the first word, nor while there is a voice.
        _ = pause(3)
        XCTAssertNil(pauses.silenceLeft)
        _ = say(1)
        XCTAssertNil(pauses.silenceLeft)
        _ = pause(0.5)
        XCTAssertNil(pauses.silenceLeft, "between two words")
        _ = pause(5.5)
        XCTAssertEqual(pauses.silenceLeft ?? 0, 4, accuracy: 0.011)
        // A word takes it back.
        _ = say(0.1)
        XCTAssertNil(pauses.silenceLeft)
    }

    func testListeningEndsWhenItsTimeIsUp() {
        pauses.longest = 5
        XCTAssertTrue(say(4.9).allSatisfy { $0.stop == nil })
        XCTAssertEqual(say(0.2).last?.stop, .limit)
    }

    func testWithoutASoundThereIsNoTelling() {
        for _ in 0..<800 {
            now += 0.05
            XCTAssertEqual(pauses.look([Level(level: 0, seconds: 0.05)], live: false, now: now), .init())
        }
        now = 60
        XCTAssertEqual(pauses.look([], live: false, now: now).stop, .limit)
    }

    func testWhatIsWorthHearing() {
        func worth(_ voice: Double, _ seconds: Double = 2, live: Bool = true, last: ListenStop? = nil, heard: Bool = false) -> Bool {
            Pauses.worthHearing(voice: voice, seconds: seconds, live: live, last: last, heard: heard)
        }
        XCTAssertTrue(worth(1))
        XCTAssertFalse(worth(0.1))
        XCTAssertFalse(worth(0.29, 0.29))
        // No sound came through the meter: no telling.
        XCTAssertTrue(worth(0, live: false))
        // Done, and nothing was heard before: a quiet voice may be there. Not when listening ended by itself.
        XCTAssertTrue(worth(0, last: .stopped))
        XCTAssertFalse(worth(0, last: .stopped, heard: true))
        XCTAssertFalse(worth(0, last: .silence))
    }
}

/// The phrases as they come off the microphone (`TapSink`, `Take`).
final class TapSinkTests: XCTestCase {
    private func buffer(_ format: AVAudioFormat, from: Int, frames: Int) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<Int(format.channelCount) {
            for i in 0..<frames { buffer.floatChannelData![channel][i] = Float(from + i) / 1_000_000 }
        }
        return buffer
    }

    private func sink(_ format: AVAudioFormat) -> TapSink {
        let sink = TapSink(recording: true)
        sink.prepare(for: format)
        return sink
    }

    /// Every sample is in one phrase or the next, in order.
    func testPhrasesAreCutWithoutAGap() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let sink = sink(format)
        for n in 0..<10 { sink.process(buffer(format, from: n * 4800, frames: 4800), AVAudioTime(hostTime: mach_absolute_time())) }
        XCTAssertEqual(sink.levels().count, 48_000 / 1024)
        // A buffer nobody has looked at yet belongs to the next phrase, with the pause's second half.
        sink.process(buffer(format, from: 48_000, frames: 4800), AVAudioTime(hostTime: mach_absolute_time()))
        let first = try XCTUnwrap(sink.cut(before: 0.25))
        sink.process(buffer(format, from: 52_800, frames: 4800), AVAudioTime(hostTime: mach_absolute_time()))
        let second = try XCTUnwrap(sink.cut())
        XCTAssertEqual(first.samples.count, 36_000)
        XCTAssertEqual(first.seconds, 0.75)
        XCTAssertEqual(second.samples.count, 57_600 - 36_000)
        let all = first.samples + second.samples
        XCTAssertEqual(all, (0..<57_600).map { Float($0) / 1_000_000 })
        XCTAssertEqual(sink.cut()?.samples.count, 0)
    }

    func testTheSilenceInFrontIsLeftOut() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let sink = sink(format)
        for n in 0..<20 { sink.process(buffer(format, from: n * 4800, frames: 4800), AVAudioTime(hostTime: mach_absolute_time())) }
        _ = sink.levels()
        sink.keep(last: 0.5)
        XCTAssertEqual(try XCTUnwrap(sink.cut()).samples.count, 24_000)
        // (no more than there is)
        sink.process(buffer(format, from: 0, frames: 4800), AVAudioTime(hostTime: mach_absolute_time()))
        sink.keep(last: 10)
        XCTAssertEqual(try XCTUnwrap(sink.cut()).samples.count, 4800)
    }

    /// A headset plugged in halfway: another rate, two channels, and the phrase goes on.
    func testAnotherMicrophoneIsConverted() throws {
        let sink = sink(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!)
        sink.process(buffer(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!, from: 0, frames: 4800), AVAudioTime(hostTime: mach_absolute_time()))
        let headset = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 2)!
        sink.prepare(for: headset)
        for n in 0..<10 { sink.process(buffer(headset, from: n * 1600, frames: 1600), AVAudioTime(hostTime: mach_absolute_time())) }
        let take = try XCTUnwrap(sink.cut())
        XCTAssertEqual(take.rate, 48_000)
        XCTAssertEqual(take.seconds, 1.1, accuracy: 0.02)
    }

    func testAPhraseIsAnM4AFile() throws {
        for rate in [48_000.0, 44_100, 24_000, 16_000] {
            var take = Take(rate: rate)
            take.samples = (0..<Int(rate * 2)).map { sin(Float($0) * 440 * 2 * .pi / Float(rate)) * 0.3 }
            let data = try XCTUnwrap(take.encoded(), "\(rate)")
            XCTAssertEqual(String(decoding: data[4..<8], as: UTF8.self), "ftyp")
            // (12 KB of sound, and no empty room to send along with it)
            XCTAssertLessThan(data.count, 20_000, "\(rate)")
            let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: url) }
            try data.write(to: url)
            let file = try AVAudioFile(forReading: url)
            XCTAssertEqual(Double(file.length) / file.fileFormat.sampleRate, 2, accuracy: 0.1, "\(rate)")
        }
        XCTAssertNil(Take().encoded())
    }
}

/// Listening from beginning to end, on the voice made up for the UI tests.
@MainActor
final class ListenerTests: XCTestCase {
    func testPhrasesAreHandedOverAtThePausesWithTheirWords() async {
        var phrases: [String] = []
        var stops: [String] = []
        var speaking: [Bool] = []
        var shown: [Int: String] = [:]
        let listener = Listener(.server, language: "en-US", simulated: true, handlers: .init(
            words: { shown[$0] = LiveWords.join($1, $2) },
            speaking: { speaking.append($0) },
            phrase: { n, phrase, last in
                guard case .recorded(let recording, let guess) = phrase else { return XCTFail("not a recording") }
                XCTAssertGreaterThan(recording.voice, 0.5)
                phrases.append("\(n) \(guess)\(last ? " (last)" : "")")
            },
            stop: { stops.append("\($0) \($1)") }))
        await listener.start()
        // Done in the middle of the last phrase's pause.
        for _ in 0..<1000 where shown[2] != SimulatedVoice.phrases[2] { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(listener.saying)
        listener.stop()
        for _ in 0..<200 where stops.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(phrases, ["0 \(SimulatedVoice.phrases[0])", "1 \(SimulatedVoice.phrases[1])", "2 \(SimulatedVoice.phrases[2]) (last)"])
        XCTAssertEqual(stops, ["stopped true"])
        XCTAssertEqual(speaking.first, true)
        XCTAssertEqual(speaking.last, false)
    }

    func testWhereTheServerHearsNothingTheWordsAreHandedOver() async {
        var phrases: [String] = []
        let listener = Listener(.device, language: "en-US", simulated: true, handlers: .init(
            words: { _, _, _ in }, speaking: { _ in },
            phrase: { _, phrase, last in
                guard case .written(let words) = phrase else { return XCTFail("not words") }
                phrases.append("\(words)\(last ? " (last)" : "")")
            }, stop: { _, _ in phrases.append("over") }))
        await listener.start()
        for _ in 0..<600 where phrases.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(phrases, [SimulatedVoice.phrases[0]])
        // Nothing more was said: nothing more is handed over.
        listener.stop()
        for _ in 0..<200 where phrases.count < 2 { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(phrases, [SimulatedVoice.phrases[0], "over"])
    }

    func testCancelHandsOverNothing() async {
        let listener = Listener(.server, language: nil, simulated: true, handlers: .init(
            words: { _, _, _ in XCTFail() }, speaking: { _ in }, phrase: { _, _, _ in XCTFail() }, stop: { _, _ in XCTFail() }))
        await listener.start()
        try? await Task.sleep(for: .milliseconds(1200))
        listener.cancel()
        try? await Task.sleep(for: .milliseconds(300))
    }

    func testARecognizerThatStartsOver() {
        XCTAssertTrue(LiveWords.startedOver(before: "tomorrow call the dentist", now: "and buy"))
        XCTAssertFalse(LiveWords.startedOver(before: "tomorrow call the dentist", now: "tomorrow call"))
        XCTAssertFalse(LiveWords.startedOver(before: "tomorrow", now: "to"))
    }
}

/// The demo's Speak: the same events as the server's, for `-demo` and the UI tests.
@MainActor
final class DemoSpeakTests: XCTestCase {
    /// A Thursday.
    private let today = DayKey("2026-10-22")!
    private var backend: DemoBackend!

    override func setUp() async throws {
        AIGate.set(true)
        backend = DemoBackend(today: today, seed: false, latency: .milliseconds(1))
    }
    override func tearDown() async throws { AIGate.set(AIConsent.shared.granted) }

    private func said(_ words: String, earlier: String = "", list: [TaskDraft] = [], audio: Bool = false) async throws -> [String] {
        var ask = SpeakAsk(today: today, weekStart: 1, day: today, earlier: earlier, list: list)
        if !audio { ask.words = words } else { ask.guess = words }
        var told: [String] = []
        for try await event in try await backend.speak(ask, audio: audio ? Recording(data: Data([1]), seconds: 2, voice: 1.5) : nil) {
            switch event {
            case .text(let text): told.append("“\(text)”")
            case .add(let task): told.append("+ \(task.title)\(task.notes.isEmpty ? "" : " (\(task.notes))"), \(task.date.days(since: today))")
            case .change(let n, let task): told.append("\(n) = \(task.title), \(task.date.days(since: today))")
            case .remove(let n): told.append("- \(n)")
            case .done: break
            }
        }
        return told
    }

    func testTheSampleTalkBecomesThreeTasks() async throws {
        let phrases = SimulatedVoice.phrases
        var told = try await said(phrases[0], audio: true)
        XCTAssertEqual(told, ["“\(phrases[0])”", "+ Call the dentist about the crown, 1"])
        told = try await said(phrases[1], earlier: phrases[0], audio: true)
        XCTAssertEqual(told, ["“\(phrases[1])”", "+ Buy oat milk, 1"])
        told = try await said(phrases[2], earlier: phrases[0] + " " + phrases[1], audio: true)
        XCTAssertEqual(told, ["“\(phrases[2])”", "+ Book the flights for March (Window seat), 1"])
        // Nothing was written down on the device: the sample goes on by itself.
        told = try await said("", earlier: phrases[0], audio: true)
        XCTAssertEqual(told.first, "“\(phrases[1])”")
    }

    func testCorrections() async throws {
        let list = [TaskDraft(title: "Call the dentist", date: today), TaskDraft(title: "Buy bread", date: today)]
        var told = try await said("no, on Saturday", list: list)
        XCTAssertEqual(told, ["2 = Buy bread, 2"])
        told = try await said("Forget the dentist", list: list)
        XCTAssertEqual(told, ["- 1"])
        told = try await said("Call mom and water the plants. Tomorrow buy a present")
        XCTAssertEqual(told, ["+ Call mom, 0", "+ Water the plants, 0", "+ Buy a present, 1"])
    }

    func testItSpendsTheDaysTokens() async throws {
        let before = try await backend.speakLeft()
        _ = try await said("Call mom")
        let after = try await backend.speakLeft()
        XCTAssertEqual(before - after, 600)
        await backend.setTokensLeft(100)
        do {
            _ = try await said("Call mom")
            XCTFail("it went through")
        } catch { XCTAssertEqual(error as? AIFailure, .limit) }
    }
}
