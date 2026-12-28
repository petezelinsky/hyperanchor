import Foundation
import QuartzCore
import Speech

/// The words as they are said, written down by this device (`Dictation` in src/components/voice/dictation.ts). They stand under the
/// sky as they come, and the moment a phrase is over this device makes its tasks of them (`Talk.sketch`); where the server hears the
/// recording it puts right what they got wrong, and they are a head start for it (`SpeakAsk.guess`). Then they are written on this
/// device and nowhere else, and a language it can't write down by itself has none. Where the server hears nothing (`alone`), they are
/// all there is: any recognizer will do.
///
/// They come phrase by phrase: at a pause the recognizer is told that the phrase is over (`endPhrase`), and what is said
/// while it makes up its mind waits for the next one, so no word is lost in between.
@MainActor
final class LiveWords {
    /// What has been heard of a phrase: the words the recognizer is sure of, and the one still being worked out.
    typealias Report = @MainActor (Phrase) -> Void

    /// The words of one phrase; `n`: its number in this listening, from 0.
    @MainActor
    final class Phrase {
        let n: Int
        fileprivate(set) var said = ""
        fileprivate(set) var saying = ""
        /// Words from stretches the recognizer has closed by itself in the middle of the phrase.
        fileprivate var kept = ""
        /// The recognizer is sure of all of it: it was listening in the right language. (It says so with its last word.)
        fileprivate(set) var sure = false
        /// Nothing more is said in it.
        fileprivate(set) var over = false
        /// The recognizer has said its last word on it.
        private(set) var settled = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        fileprivate init(_ n: Int) { self.n = n }

        var text: String { LiveWords.join(said, saying) }

        /// Once the recognizer has said its last word on it.
        func finished() async -> String {
            if !settled { await withCheckedContinuation { waiting.append($0) } }
            return text
        }

        fileprivate func settle() {
            settled = true
            for one in waiting { one.resume() }
            waiting = []
        }
    }

    private var language: String
    private let alone: Bool
    /// Words it should expect: the person's own, and what they end a list with (`SpokenLanguage.hints`).
    private let hints: [String]
    private let simulated: Bool
    private let report: Report
    private var recognizer: SFSpeechRecognizer?
    private var sink: TapSink?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var phrase = Phrase(0)
    /// The phrase before, until the recognizer has said its last word on it.
    private var ending: Phrase?
    /// What the recognizer has made of its present stretch.
    private var stretch = ""
    private var generation = 0
    private var restarts = 0
    private var wanted = false
    private var later: Task<Void, Never>?
    /// The recognizer keeps refusing: no more words will come.
    var gaveUp: @MainActor () -> Void = {}

    /// `language`: a tag such as "ru-RU" (the guess, or the one picked in Settings).
    init(language: String, hints: [String] = [], alone: Bool = false, simulated: Bool, report: @escaping Report) {
        self.language = language
        self.hints = hints
        self.alone = alone
        self.simulated = simulated
        self.report = report
    }

    /// A recognizer that writes `language` down. For the eye: on this device, with nothing sent anywhere, and never
    /// another language's (words in the wrong one help nobody). `alone`: as named, then with the language's usual region,
    /// then the device's own.
    nonisolated static func recognizer(for language: String, alone: Bool = false) -> SFSpeechRecognizer? {
        for tag in [language, SpokenLanguage.withRegion(SpokenLanguage.base(language))] {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: tag)), alone || (r.supportsOnDeviceRecognition && r.isAvailable) { return r }
        }
        return alone ? SFSpeechRecognizer() : nil
    }

    /// The person hasn't been asked yet whether speech recognition may be used.
    static var asks: Bool { SFSpeechRecognizer.authorizationStatus() == .notDetermined }

    /// (The system takes its time to find a recognizer and to start one: never on the main thread.)
    private struct Found: @unchecked Sendable {
        let recognizer: SFSpeechRecognizer?
        let ready: Bool
    }
    private struct Started: @unchecked Sendable { let task: SFSpeechRecognitionTask }

    /// Whether speech recognition may be used; asks the first time.
    static func allowed() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { done in
                SFSpeechRecognizer.requestAuthorization { @Sendable status in done.resume(returning: status == .authorized) }
            }
        default: return false
        }
    }

    /// Before the microphone opens: finds the recognizer, asks for speech recognition the first time (only when there is
    /// one: otherwise there is nothing to ask for), and points the microphone's audio at it. What is in the way, when there
    /// will be no words.
    func prepare(_ sink: TapSink) async -> ListenStop? {
        let found = await Task.detached(priority: .userInitiated) { [language, alone] in
            let recognizer = Self.recognizer(for: language, alone: alone)
            return Found(recognizer: recognizer, ready: recognizer?.isAvailable ?? false)
        }.value
        guard let recognizer = found.recognizer else { return .network }
        guard await Self.allowed() else { return .recognitionDenied }
        // (one that isn't available right now works on Apple's servers and has no connection)
        guard found.ready || recognizer.isAvailable else { return .network }
        self.recognizer = recognizer
        self.sink = sink
        wanted = true
        openStretch()
        return nil
    }

    /// The made-up voice starts: its words come as it says them.
    func act() {
        wanted = true
        let started = CACurrentMediaTime()
        later = Task { [weak self] in
            for script in SimulatedVoice.script {
                for (i, word) in script.enumerated() {
                    try? await Task.sleep(for: .seconds(max(0, started + word.at - CACurrentMediaTime())))
                    guard let self, self.wanted, !Task.isCancelled else { return }
                    self.phrase.said = script[..<i].map(\.word).joined(separator: " ")
                    self.phrase.saying = word.word
                    self.report(self.phrase)
                }
                guard let self else { return }
                self.phrase.said = self.phrase.text
                self.phrase.saying = ""
                self.report(self.phrase)
            }
        }
    }

    /// The phrase being said now.
    var now: Phrase { phrase }

    /// The phrase is over: its words so far (they may still change: `finished`). What is said from now on is the next one.
    func endPhrase() -> Phrase {
        // (the recognizer never said its last word on the one before: it stays as it is)
        if ending != nil { endingOver() }
        let over = phrase
        over.over = true
        phrase = Phrase(over.n + 1)
        guard let request else {
            over.settle()
            return over
        }
        ending = over
        self.request = nil
        sink?.holdForNextRequest()
        request.endAudio()
        let now = generation
        later = Task { [weak self] in
            // (what is said meanwhile waits for it, and its words with it)
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, !Task.isCancelled, self.generation == now else { return }
            self.endingOver()
        }
        return over
    }

    /// Another language is spoken than it listens in: that one's recognizer writes from the next phrase on, or from now, while nothing has
    /// been said in this one yet. (None on this device: all stays as it is.)
    func listen(in language: String) {
        guard !simulated, wanted, SpokenLanguage.base(language) != SpokenLanguage.base(self.language) else { return }
        self.language = language
        Task {
            let found = await Task.detached(priority: .userInitiated) { Found(recognizer: Self.recognizer(for: language), ready: true) }.value
            guard let recognizer = found.recognizer, wanted, self.language == language else { return }
            self.recognizer = recognizer
            guard phrase.text.isEmpty, ending == nil, let request else { return }
            sink?.holdForNextRequest()
            request.endAudio()
            task?.cancel()
            openStretch()
        }
    }

    /// Listening is over: no more words come. What was shown stays where the screen keeps it.
    func stop() {
        wanted = false
        generation += 1
        later?.cancel()
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        sink?.setRequest(nil)
        sink = nil
        ending?.settle()
        ending = nil
        phrase.settle()
    }

    // MARK: Stretches

    /// A new request to the recognizer (it may end a stretch by itself, after a pause or its own time limit); the
    /// microphone stays open between them.
    private func openStretch() {
        guard wanted, let recognizer, let sink else { return }
        generation += 1
        stretch = ""
        let now = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = hints
        // On the device wherever it can be; for the eye, there and nowhere else.
        request.requiresOnDeviceRecognition = !alone || recognizer.supportsOnDeviceRecognition
        self.request = request
        sink.setRequest(request)
        let heard: @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void = { [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let lastWord = result?.bestTranscription.segments.last?.substringRange.location
            let final = result?.isFinal ?? false
            let failed = error != nil
            // (0: it doesn't say how sure it is)
            let sure = result.map { $0.bestTranscription.segments.map(\.confidence) }.map { $0.reduce(0, +) / Float(max(1, $0.count)) } ?? 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.received(now, text: text, lastWord: lastWord, sure: sure, final: final, failed: failed)
                }
            }
        }
        let with = Asked(recognizer: recognizer, request: request)
        Task {
            let started = await Task.detached(priority: .userInitiated) {
                Started(task: with.recognizer.recognitionTask(with: with.request, resultHandler: heard))
            }.value
            // (another stretch has begun meanwhile, or listening is over)
            if generation == now, self.request === request || ending != nil { task = started.task } else { started.task.cancel() }
        }
    }

    private struct Asked: @unchecked Sendable {
        let recognizer: SFSpeechRecognizer
        let request: SFSpeechAudioBufferRecognitionRequest
    }

    /// So sure of its words is a recognizer that hears its own language; of another one's it makes words it is far less sure of.
    private static let sureFrom: Float = 0.6

    private func received(_ now: Int, text: String, lastWord: Int?, sure: Float, final: Bool, failed: Bool) {
        guard now == generation, wanted else { return }
        let phrase = ending ?? phrase
        if !text.isEmpty {
            // After a pause some recognizers start their text over, without what was said before it: when what comes
            // is far shorter than what was there (a correction never is), the words from before are kept.
            if Self.startedOver(before: stretch, now: text) { phrase.kept = phrase.text }
            stretch = text
            // The last word is the one still being worked out.
            let cut = final ? (text as NSString).length : min(lastWord ?? 0, (text as NSString).length)
            phrase.said = Self.join(phrase.kept, (text as NSString).substring(to: cut))
            phrase.saying = (text as NSString).substring(from: cut)
            restarts = 0
            phrase.sure = sure >= Self.sureFrom
            report(phrase)
        }
        guard final || failed else { return }
        if ending != nil { return endingOver() }
        // The recognizer stopped by itself: what it heard is kept, and listening goes on in a new stretch. One that keeps
        // refusing is left alone (the words stop; the recording doesn't).
        phrase.kept = phrase.text
        phrase.said = phrase.text
        phrase.saying = ""
        restarts += 1
        request = nil
        guard restarts <= 6 else {
            stop()
            return gaveUp()
        }
        sink?.holdForNextRequest()
        report(phrase)
        later = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled, self.generation == now else { return }
            self.openStretch()
        }
    }

    /// The last word on the phrase before has been said: the recognizer goes on with the one being said now.
    private func endingOver() {
        later?.cancel()
        task?.cancel()
        ending?.settle()
        ending = nil
        openStretch()
    }

    /// Whether `now` is a new start rather than `before` with more words or a correction: `before` had some length to
    /// it, and `now` is under half of it and isn't how it began.
    nonisolated static func startedOver(before: String, now: String) -> Bool {
        before.count >= 16 && now.count * 2 < before.count && !before.hasPrefix(now)
    }

    nonisolated static func join(_ parts: String...) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
