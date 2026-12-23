import AVFoundation

/// The chime when the focus timer is up, made on the spot as the web makes it (voice/sound.ts): three unhurried drops,
/// each a little lower — sines whose pitch glides down, with a quick rise and a soft tail. It mixes with whatever else
/// is playing and stays silent when the ring switch is set to silent. All of it happens away from the main thread:
/// making the sound takes a moment, and so does reaching the audio.
actor Chime {
    static let shared = Chime()

    private var player: AVAudioPlayer?

    /// Makes the sound, so it is there when the time is up. The audio hardware is left alone until it plays.
    nonisolated func prepare() {
        Task(priority: .utility) { await make() }
    }

    nonisolated func play() {
        Task(priority: .userInitiated) { await sound() }
    }

    func make() {
        // Said before there is a player: as the system sets it (or as Speak leaves it) a first sound silences the music
        // someone works to.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: .mixWithOthers)
        if player == nil { player = try? AVAudioPlayer(data: Self.drops, fileTypeHint: AVFileType.wav.rawValue) }
    }

    private func sound() {
        make()
        player?.currentTime = 0
        player?.play()
    }

    /// The three drops as a 16-bit mono WAV: 880 → 784 Hz, then 784 → 659 Hz a third of a second later, then 659 → 523 Hz.
    private static let drops: Data = {
        let rate = 44_100.0
        let drops: [(from: Double, to: Double, at: Double, gain: Double, tail: Double)] = [
            (880, 784, 0, 0.09, 0.9),
            (784, 659, 0.34, 0.08, 0.9),
            (659, 523, 0.68, 0.075, 1.3),
        ]
        let glide = 0.06
        let rise = 0.014
        // Phones play quieter than computers: the same shape, a little louder.
        let boost = 1.8
        var samples = [Double](repeating: 0, count: Int((0.02 + 0.68 + 1.3 + 0.06) * rate))
        for drop in drops {
            let first = Int((0.02 + drop.at) * rate)
            let count = Int((drop.tail + 0.05) * rate)
            var phase = 0.0
            for n in 0..<count where first + n < samples.count {
                let t = Double(n) / rate
                let frequency = t < glide ? drop.from * pow(drop.to / drop.from, t / glide) : drop.to
                phase += 2 * .pi * frequency / rate
                let gain = t < rise
                    ? 0.0001 * pow(drop.gain / 0.0001, t / rise)
                    : t < drop.tail ? drop.gain * pow(0.0001 / drop.gain, (t - rise) / (drop.tail - rise)) : 0
                samples[first + n] += sin(phase) * gain * boost
            }
        }
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // mono
        append(UInt32(rate))
        append(UInt32(rate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(bytes)
        let wave = samples.map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }
        wave.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }()
}
