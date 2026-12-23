import AVFoundation

/// The microphone, open for one stretch of listening: the audio session (record only, with as little of the system's
/// processing as it allows) and the engine whose tap feeds a `TapSink`. Opening and closing run in order on a queue of
/// their own, since the session can take a moment, never on the main thread. A call, Siri or headphones pulled out end the
/// listening (`onInterruption`); what was heard up to then is kept by whoever listens.
final class Microphone: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.hyperanchor.microphone", qos: .userInitiated)
    private let engine = AVAudioEngine()
    /// On `queue`: the sink the tap feeds while the microphone is open.
    private var sink: TapSink?
    private let onInterruption: @MainActor @Sendable () -> Void
    private var observers: [NSObjectProtocol] = []

    init(onInterruption: @escaping @MainActor @Sendable () -> Void) {
        self.onInterruption = onInterruption
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw.flatMap({ AVAudioSession.InterruptionType(rawValue: $0) }) == .began else { return }
            MainActor.assumeIsolated { onInterruption() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onInterruption() }
        })
        // The headphones someone was talking into are gone: the phone in their hand mustn't listen on instead.
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard raw.flatMap({ AVAudioSession.RouteChangeReason(rawValue: $0) }) == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { onInterruption() }
        })
        // A headset plugged in can change what the microphone delivers: the engine stops, and is started again with the
        // new input (what is kept is converted to one format).
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.restart() }
        })
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Whether the microphone may be used; asks the first time.
    static func allowed() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .denied: false
        default: await AVAudioApplication.requestRecordPermission()
        }
    }

    /// Opens the microphone into `sink`: nil once audio is flowing, otherwise what's in the way.
    func open(_ sink: TapSink) async -> ListenStop? {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: self.openNow(sink)) }
        }
    }

    /// Closes the microphone (the sink keeps what it has) and gives the audio back to other apps.
    func close() async {
        await withCheckedContinuation { done in
            queue.async {
                self.closeNow()
                done.resume()
            }
        }
    }

    private func openNow(_ sink: TapSink) -> ListenStop? {
        closeNow()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: [])
            // (iOS mutes what the hand feels while the microphone is open, unless asked not to)
            try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
        } catch {
            return session.isInputAvailable ? .error : .noMicrophone
        }
        guard session.isInputAvailable else {
            deactivate()
            return .noMicrophone
        }
        self.sink = sink
        guard tap(into: sink) else {
            self.sink = nil
            deactivate()
            return engine.inputNode.outputFormat(forBus: 0).channelCount == 0 ? .noMicrophone : .error
        }
        return nil
    }

    /// Taps the input in the format it delivers now and starts the engine.
    private func tap(into sink: TapSink) -> Bool {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        sink.prepare(for: format)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, when in
            sink.process(buffer, when)
        }
        engine.prepare()
        do {
            try engine.start()
            return true
        } catch {
            input.removeTap(onBus: 0)
            return false
        }
    }

    private func restart() {
        guard let sink else { return }
        engine.inputNode.removeTap(onBus: 0)
        guard tap(into: sink) else {
            closeNow()
            let interrupted = onInterruption
            Task { @MainActor in interrupted() }
            return
        }
    }

    private func closeNow() {
        guard sink != nil else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        sink = nil
        deactivate()
    }

    private func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
