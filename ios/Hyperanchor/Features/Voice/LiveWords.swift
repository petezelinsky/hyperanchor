import Foundation
import QuartzCore
import Speech

/// The words as they are said, written down by this device (`Dictation` in src/components/voice/dictation.ts). Where the
/// server hears the recording they are for the eye (they stand under the sky as they come) and a head start for it
/// (`SpeakAsk.guess`); then they are written on this device and nowhere else, and a language it can't write down by itself
/// has none. Where the server hears nothing (`alone`), they are all there is: any recognizer will do.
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
        private var settled = false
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

    private let language: String
    private let alone: Bool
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
    init(language: String, alone: Bool = false, simulated: Bool, report: @escaping Report) {
        self.language = language
        self.alone = alone
        self.simulated = simulated
        self.report = report
    }

    /// A recognizer that writes `language` down. For the eye: on this device, with nothing sent anywhere, and never
    /// another language's (words in the wrong one help nobody). `alone`: as named, then with the language's usual region,
    /// then the device's own.
    static func recognizer(for language: String, alone: Bool = false) -> SFSpeechRecognizer? {
        for tag in [language, SpokenLanguage.withRegion(SpokenLanguage.base(language))] {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: tag)), alone || (r.supportsOnDeviceRecognition && r.isAvailable) { return r }
        }
        return alone ? SFSpeechRecognizer() : nil
    }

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
        guard let recognizer = Self.recognizer(for: language, alone: alone) else { return .network }
        guard await Self.allowed() else { return .recognitionDenied }
        // (one that isn't available right now works on Apple's servers and has no connection)
        guard recognizer.isAvailable else { return .network }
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

    /// The phrase is over: its words so far (they may still change: `finished`). What is said from now on is the next one.
    func endPhrase() -> Phrase {
        // (the recognizer never said its last word on the one before: it stays as it is)
        if ending != nil { endingOver() }
        let over = phrase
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
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, self.generation == now else { return }
            self.endingOver()
        }
        return over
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
        // On the device wherever it can be; for the eye, there and nowhere else.
        request.requiresOnDeviceRecognition = !alone || recognizer.supportsOnDeviceRecognition
        self.request = request
        sink.setRequest(request)
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let lastWord = result?.bestTranscription.segments.last?.substringRange.location
            let final = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.received(now, text: text, lastWord: lastWord, final: final, failed: failed)
                }
            }
        }
    }

    private func received(_ now: Int, text: String, lastWord: Int?, final: Bool, failed: Bool) {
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
