import Foundation
import Speech

/// The words as they are said, for the eye only. Where the server writes the recording down (`Recorder`), nothing would
/// show until the person is done; so Apple's recognizer reads the same microphone and writes the words under the sky as
/// they come. It runs on this device and nowhere else: a language the device can't write down by itself gets no words
/// (the sky still listens, and the server still writes the recording down, in any language). What it hears is never the
/// tasks' source: once the person is done, the server's own words take its place. It asks for speech recognition the
/// first time; refused, listening goes on without the words.
@MainActor
final class LiveWords {
    /// What has been heard so far: the words it is sure of, and the one still being worked out.
    typealias Report = @MainActor (_ said: String, _ saying: String) -> Void

    private let language: String
    private let simulated: Bool
    private let report: Report
    private var recognizer: SFSpeechRecognizer?
    private var sink: TapSink?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Words from stretches the recognizer has already closed.
    private var kept = ""
    private var said = ""
    private var saying = ""
    private var generation = 0
    private var restarts = 0
    private var wanted = false
    private var acting: Task<Void, Never>?

    /// `language`: a tag such as "ru-RU" (the guess, or the one picked in Settings).
    init(language: String, simulated: Bool, report: @escaping Report) {
        self.language = language
        self.simulated = simulated
        self.report = report
    }

    /// A recognizer that writes `language` down on this device, with nothing sent anywhere; nil when there's none (then
    /// there are no words to show while listening). Never another language's: words in the wrong one help nobody.
    static func recognizer(for language: String) -> SFSpeechRecognizer? {
        for tag in [language, SpokenLanguage.withRegion(SpokenLanguage.base(language))] {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: tag)), r.supportsOnDeviceRecognition, r.isAvailable { return r }
        }
        return nil
    }

    /// Before the microphone opens: finds the recognizer, asks for speech recognition the first time (only when this
    /// device can write the language down: otherwise there is nothing to ask for), and points the microphone's audio
    /// at it. False when there will be no words (listening goes on all the same).
    func prepare(_ sink: TapSink) async -> Bool {
        guard !simulated else { return true }
        guard let recognizer = Self.recognizer(for: language), await Dictation.allowed() else { return false }
        self.recognizer = recognizer
        self.sink = sink
        wanted = true
        openStretch()
        return true
    }

    /// The microphone is open (or, in the UI tests, the made-up voice starts).
    func begin() {
        guard simulated else { return }
        wanted = true
        acting = Task { [weak self] in
            // The made-up voice speaks from 0.6 s for three seconds: the words keep its pace.
            let words = Dictation.sample.split(separator: " ").map(String.init)
            try? await Task.sleep(for: .milliseconds(650))
            for i in words.indices {
                guard let self, self.wanted, !Task.isCancelled else { return }
                self.report(words[..<i].joined(separator: " "), words[i])
                try? await Task.sleep(for: .milliseconds(150))
            }
            guard let self, self.wanted, !Task.isCancelled else { return }
            self.report(Dictation.sample, "")
        }
    }

    /// Listening is over: no more words come. What was shown stays where the screen keeps it.
    func stop() {
        wanted = false
        acting?.cancel()
        generation += 1
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        sink?.setRequest(nil)
        sink = nil
    }

    // MARK: Stretches

    /// A new request to the recognizer (it ends a stretch by itself after a pause); the microphone stays open between
    /// them, and the words of the stretches before are kept.
    private func openStretch() {
        guard let recognizer, let sink else { return }
        generation += 1
        let stretch = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        // On this device only: what is said stays on it.
        request.requiresOnDeviceRecognition = true
        self.request = request
        sink.setRequest(request)
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let lastWord = result?.bestTranscription.segments.last?.substringRange.location
            let final = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.received(stretch, text: text, lastWord: lastWord, final: final, failed: failed)
                }
            }
        }
    }

    private func received(_ stretch: Int, text: String, lastWord: Int?, final: Bool, failed: Bool) {
        guard stretch == generation, wanted else { return }
        if !text.isEmpty {
            // After a pause some recognizers start their text over, without what was said before it: when what comes
            // is far shorter than what was there (a correction never is), the words from before are kept.
            let before = Self.join(said, saying)
            if Self.startedOver(before: before, now: text) { kept = Self.join(kept, before) }
            if final {
                said = text
                saying = ""
            } else {
                // The last word is the one still being worked out.
                let cut = min(lastWord ?? 0, (text as NSString).length)
                said = (text as NSString).substring(to: cut).trimmingCharacters(in: .whitespaces)
                saying = (text as NSString).substring(from: cut)
            }
            restarts = 0
            report(Self.join(kept, said), saying)
        }
        guard final || failed else { return }
        // This stretch is over: what it heard is kept, and listening goes on in a new one. A recognizer that keeps
        // refusing is left alone (the words stop; the recording doesn't).
        kept = Self.join(kept, said, saying)
        said = ""
        saying = ""
        restarts += 1
        guard restarts <= 6 else { return stop() }
        report(kept, "")
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, self.wanted, self.generation == stretch else { return }
            self.openStretch()
        }
    }

    /// Whether `now` is a new start rather than `before` with more words or a correction: `before` had some length to
    /// it, and `now` is under half of it and isn't how it began.
    nonisolated static func startedOver(before: String, now: String) -> Bool {
        before.count >= 16 && now.count * 2 < before.count && !before.hasPrefix(now)
    }

    private static func join(_ parts: String...) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
