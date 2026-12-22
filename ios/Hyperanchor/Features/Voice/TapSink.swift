import AudioToolbox
import AVFoundation
import QuartzCore
import Speech

/// A phrase as it goes to the server: AAC in an M4A file's bytes, how long it is, and how much of it was a voice (in
/// seconds; 0: there was no telling).
struct Recording: Sendable, Equatable {
    let data: Data
    let seconds: Double
    var voice: Double = 0

    /// What the server is told the audio is (it names the file `speech.m4a` for the speech model).
    static let mimeType = "audio/x-m4a"
}

/// What listening gives while it runs: what was heard a moment ago (for the sky), and how loud every moment since the last
/// look was (for telling a voice from a pause).
protocol HeardSource: AnyObject, Sendable {
    /// What to show at `now` (seconds on the media clock): readings are played back a buffer behind the microphone, so
    /// the sky moves smoothly although the audio arrives in tenths of a second.
    func heard(at now: Double) -> Heard?
    /// How loud it has been since the last call, moment by moment.
    func levels() -> [Level]
    /// Whether any sound has come through yet.
    var live: Bool { get }
}

/// A phrase's sound as it came from the microphone, one channel of it.
struct Take: Sendable {
    var samples: [Float] = []
    var rate: Double = 48_000
    var seconds: Double { Double(samples.count) / rate }

    /// The same as AAC in an M4A file's bytes, at 48 kbit/s as the web records it. Some milliseconds of work, never on the
    /// main thread; the file it passes through is gone when it is done.
    ///
    /// Written with Audio Toolbox, which can be told how long the sound is: AVAudioFile keeps 60 KB of empty room in the
    /// head of every file, five times what a short phrase weighs, and the phrase would wait for it on a slow network.
    func encoded() -> Data? {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
        guard !samples.isEmpty, let format else { return nil }
        let url = FileManager.default.temporaryDirectory.appending(path: "speech-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        var aac = AudioStreamBasicDescription()
        aac.mSampleRate = rate
        aac.mFormatID = kAudioFormatMPEG4AAC
        aac.mFramesPerPacket = 1024
        aac.mChannelsPerFrame = 1
        var opened: ExtAudioFileRef?
        guard ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &aac, nil, AudioFileFlags.eraseFile.rawValue, &opened) == noErr,
              let file = opened else { return nil }
        let written = write(to: file, from: format)
        // (closing it finishes the file)
        guard ExtAudioFileDispose(file) == noErr, written else { return nil }
        return try? Data(contentsOf: url)
    }

    private func write(to file: ExtAudioFileRef, from format: AVAudioFormat) -> Bool {
        let pointer = UInt32(MemoryLayout<OpaquePointer>.size)
        guard ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), format.streamDescription) == noErr else { return false }
        var bytes = pointer
        var converter: AudioConverterRef?
        ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &bytes, &converter)
        if let converter {
            // (a rate that doesn't take it, a headset's 16 kHz, keeps the encoder's own)
            var bits: UInt32 = 48_000
            AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 4, &bits)
            var config: OpaquePointer?
            ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig, pointer, &config)
        }
        var container: AudioFileID?
        bytes = pointer
        ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioFile, &bytes, &container)
        if let container {
            var seconds = seconds
            AudioFileSetProperty(container, kAudioFilePropertyReserveDuration, 8, &seconds)
        }
        return samples.withUnsafeBufferPointer { samples in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 1, mDataByteSize: UInt32(samples.count * MemoryLayout<Float>.size), mData: UnsafeMutableRawPointer(mutating: samples.baseAddress)))
            return ExtAudioFileWrite(file, UInt32(samples.count), &list) == noErr
        }
    }
}

/// The tap's side of listening, on the audio engine's own thread: it keeps the sound of the phrase being said, feeds the
/// device's speech recognizer and works out the meter. The main thread reaches its state only through the two locks.
final class TapSink: HeardSource, @unchecked Sendable {
    /// Guards what the tap writes to: the phrase, the converter, the recognizer's request, the meter and its levels.
    private let lock = NSLock()
    /// Guards what the sky takes, every frame.
    private let readLock = NSLock()

    /// The phrase being said (nil: nothing is recorded, only the recognizer and the sky listen).
    private var take: Take?
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    /// Between two requests: what was said meanwhile, for the next one (nil: nobody is waiting for it).
    private var held: [AVAudioPCMBuffer]?
    private var analyzer: SpectrumAnalyzer?
    /// The levels nobody has looked at yet, and how many seconds of sound have come in since the last look.
    private var unread: [Level] = []
    private var since = 0.0
    private var until = 0.0

    private var pending: [(time: Double, heard: Heard)] = []
    private var shown: Heard?
    private var latency = 0.13

    init(recording: Bool) {
        take = recording ? Take() : nil
    }

    /// Ready for audio in `format`: what is kept has one channel, at the rate of the first microphone (the others are
    /// converted to it); the meter follows each one's own.
    func prepare(for format: AVAudioFormat) {
        lock.lock()
        defer { lock.unlock() }
        if analyzer?.sampleRate != format.sampleRate { analyzer = SpectrumAnalyzer(sampleRate: format.sampleRate) }
        guard take != nil, self.format == nil else { return }
        let rate = min(format.sampleRate, 48_000)
        self.format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
        take?.rate = rate
    }

    /// The recognizer's request the audio goes to, starting with what waited for it; or none.
    func setRequest(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        self.request = request
        for buffer in held ?? [] { request?.append(buffer) }
        held = nil
        lock.unlock()
    }

    /// The recognizer is between two requests: what is said meanwhile waits for the next one.
    func holdForNextRequest() {
        lock.lock()
        request = nil
        held = []
        lock.unlock()
    }

    /// The phrase is over: its sound, up to `before` seconds before the last look (nil: all there is). The next phrase
    /// begins with the very next sample.
    func cut(before: Double? = nil) -> Take? {
        lock.lock()
        defer { lock.unlock() }
        guard var was = take else { return nil }
        let end = before.map { was.samples.count - Int(($0 + since) * was.rate) } ?? was.samples.count
        take = Take(samples: Array(was.samples.suffix(from: max(0, end))), rate: was.rate)
        was.samples.removeSubrange(max(0, end)...)
        return was
    }

    /// The phrase began late: of what came before the last look, only the last `seconds` are kept.
    func keep(last seconds: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard let had = take else { return }
        take?.samples.removeFirst(max(0, had.samples.count - Int((seconds + since) * had.rate)))
    }

    /// One buffer from the microphone.
    func process(_ buffer: AVAudioPCMBuffer, _ when: AVAudioTime) {
        let length = Int(buffer.frameLength)
        guard length > 0 else { return }
        let rate = buffer.format.sampleRate
        let start = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : CACurrentMediaTime() - Double(length) / rate
        var readings: [(time: Double, heard: Heard)] = []
        lock.lock()
        if let request { request.append(buffer) } else if held != nil, let copy = buffer.copy() as? AVAudioPCMBuffer { held?.append(copy) }
        if take != nil { record(buffer) }
        if let samples = buffer.floatChannelData?[0] {
            analyzer?.feed(samples, count: length) { end, heard in
                readings.append((start + Double(end) / rate, heard))
            }
        }
        unread += readings.map { Level(level: $0.heard.level, seconds: Double(SpectrumAnalyzer.hop) / rate) }
        since += Double(length) / rate
        until = start + Double(length) / rate
        lock.unlock()
        readLock.lock()
        pending += readings
        if pending.count > 64 { pending.removeFirst(pending.count - 64) }
        latency = Double(length) / rate + 0.03
        readLock.unlock()
    }

    /// Onto the phrase's end, converted when the microphone's format isn't the phrase's (another rate, more channels).
    private func record(_ buffer: AVAudioPCMBuffer) {
        guard let format else { return }
        guard buffer.format != format else { return append(buffer) }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.downmix = true
        }
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var given = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if given {
                inputStatus.pointee = .noDataNow
                return nil
            }
            given = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status != .error { append(out) }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard let from = buffer.floatChannelData?[0] else { return }
        take?.samples.append(contentsOf: UnsafeBufferPointer(start: from, count: Int(buffer.frameLength)))
    }

    func heard(at now: Double) -> Heard? {
        readLock.lock()
        defer { readLock.unlock() }
        let due = now - latency
        var taken = 0
        while taken < pending.count, pending[taken].time <= due {
            shown = pending[taken].heard
            taken += 1
        }
        if taken > 0 { pending.removeFirst(taken) }
        return shown
    }

    func levels() -> [Level] {
        lock.lock()
        defer { lock.unlock() }
        defer { (unread, since) = ([], 0) }
        return unread
    }

    var live: Bool {
        lock.lock()
        defer { lock.unlock() }
        return analyzer?.live ?? false
    }

    /// Up to which moment (on the media clock) the sound has arrived.
    var heardUntil: Double {
        lock.lock()
        defer { lock.unlock() }
        return until
    }
}
