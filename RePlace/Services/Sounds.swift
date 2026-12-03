import AppKit

/// The quiet sounds that confirm what happened on the iPhone: breathing synth chords, low and
/// wide, whose brightness opens and closes again in a soft room. They are computed instead of
/// shipped as audio files.
nonisolated enum SoundEffect: CaseIterable {
    case locationSet, reset, arrived

    /// The setting that mutes all effects. On unless the user turned it off.
    static let enabledKey = "soundEffects"

    static let sampleRate = 44_100
    /// Loudest sample relative to full scale; deliberately low.
    static let volume = 0.17

    /// One note of a phrase.
    struct Note {
        var frequency: Double
        var start: Double       // seconds
        var level = 1.0
        var pan = 0.0           // -1 left ... 1 right
        var decay = 4.0         // how fast it dies away
    }

    var phrase: [Note] {
        switch self {
        case .locationSet:  // D major seventh, opening upwards from D3
            [Note(frequency: 146.83, start: 0.00, level: 0.90),
             Note(frequency: 220.00, start: 0.02, level: 0.65, pan: -0.5),
             Note(frequency: 369.99, start: 0.10, level: 0.55, pan: 0.5),
             Note(frequency: 440.00, start: 0.22, level: 0.45, pan: -0.2),
             Note(frequency: 554.37, start: 0.30, level: 0.30, pan: 0.2)]
        case .reset:        // falling to rest on A2
            [Note(frequency: 369.99, start: 0.00, level: 0.45, pan: 0.45, decay: 6),
             Note(frequency: 293.66, start: 0.09, level: 0.50, pan: -0.45, decay: 5),
             Note(frequency: 220.00, start: 0.18, level: 0.65),
             Note(frequency: 110.00, start: 0.30, level: 0.85, decay: 3.2)]
        case .arrived:      // two soft steps, then the home chord on D
            [Note(frequency: 196.00, start: 0.00, level: 0.70, pan: -0.4, decay: 5),
             Note(frequency: 293.66, start: 0.05, level: 0.55, pan: 0.4, decay: 5),
             Note(frequency: 220.00, start: 0.34, level: 0.65, pan: -0.4, decay: 5),
             Note(frequency: 329.63, start: 0.39, level: 0.55, pan: 0.4, decay: 5),
             Note(frequency: 146.83, start: 0.70, level: 0.95, decay: 2.2),
             Note(frequency: 369.99, start: 0.71, level: 0.55, pan: -0.5, decay: 2.5),
             Note(frequency: 440.00, start: 0.73, level: 0.50, pan: 0.5, decay: 2.5),
             Note(frequency: 659.25, start: 0.82, level: 0.28, decay: 2.5)]
        }
    }

    var duration: Double {
        switch self {
        case .locationSet: 1.7
        case .reset: 1.6
        case .arrived: 2.7
        }
    }

    /// Early reflections of a soft room: delay in seconds and level. They alternate sides.
    private static let room: [(delay: Double, level: Double)] = [
        (0.023, 0.17), (0.041, 0.13), (0.067, 0.11), (0.097, 0.09), (0.139, 0.07), (0.191, 0.055), (0.263, 0.04),
    ]

    /// Rises smoothly from 0 to 1 within `length` seconds.
    private static func swell(_ time: Double, _ length: Double) -> Double {
        time <= 0 ? 0 : (1 - cos(.pi * min(time / length, 1))) / 2
    }

    /// One note at `time` seconds after it began. `side` is -1 for the left and 1 for the right
    /// channel; they are tuned a hair apart, which makes the sound wide.
    private static func voice(_ note: Note, at time: Double, side: Double) -> Double {
        let phase = 2 * .pi * note.frequency * time
        let open = swell(time, 0.20) * exp(-time * 2.2)  // how bright it is right now
        var value = 0.0
        // A soft saw wave: harmonics that fade in and out with the brightness.
        for harmonic in 1...7 {
            let k = Double(harmonic)
            let level = pow(1 / k, 1.25) * exp(-(k - 1) * (0.85 - 0.6 * open))
            value += (sin(phase * k * (1 + 0.0035 * side)) + sin(phase * k * (1 - 0.0012 * side))) * 0.5 * level
        }
        value += sin(phase * 0.5) * 0.35  // the body one octave below
        return value * swell(time, 0.07) * exp(-time * note.decay * 0.65) * note.level
    }

    /// Left and right channel, samples between -1 and 1.
    func samples() -> (left: [Double], right: [Double]) {
        let rate = Double(Self.sampleRate)
        let count = Int(duration * rate)
        var left = [Double](repeating: 0, count: count)
        var right = left

        // Equal power panning keeps a note equally loud wherever it sits.
        for note in phrase {
            let first = Int(note.start * rate)
            let angle = (note.pan + 1) * .pi / 4
            for i in first..<count {
                let time = Double(i - first) / rate
                left[i] += Self.voice(note, at: time, side: -1) * cos(angle)
                right[i] += Self.voice(note, at: time, side: 1) * sin(angle)
            }
        }

        let dry = (left, right)
        for (number, reflection) in Self.room.enumerated() {
            let offset = Int(reflection.delay * rate)
            let swapped = number.isMultiple(of: 2)
            for i in offset..<count {
                left[i] += (swapped ? dry.1 : dry.0)[i - offset] * reflection.level * 1.15
                right[i] += (swapped ? dry.0 : dry.1)[i - offset] * reflection.level * 1.15
            }
        }

        // A low-pass keeps it dark and soft.
        let smoothing = 1 - exp(-2 * .pi * 2_600 / rate)
        var last = (0.0, 0.0)
        for i in 0..<count {
            last.0 += smoothing * (left[i] - last.0)
            last.1 += smoothing * (right[i] - last.1)
            left[i] = last.0
            right[i] = last.1
        }

        // Normalize to the quiet target volume and reach exactly zero at the end, so nothing clicks.
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0, 1e-9)
        let fade = Int(0.35 * rate)
        for i in 0..<count {
            let gain = Self.volume / peak * min(Double(count - 1 - i) / Double(fade), 1)
            left[i] *= gain
            right[i] *= gain
        }
        return (left, right)
    }

    /// The effect as a 16-bit stereo WAV file in memory.
    func waveFile() -> Data {
        let (left, right) = samples()
        var data = Data(capacity: 44 + left.count * 4)
        func text(_ value: String) { data.append(contentsOf: Array(value.utf8)) }
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(left.count * 4)
        text("RIFF"); number(36 + byteCount); text("WAVE")
        text("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(2))
        number(UInt32(Self.sampleRate)); number(UInt32(Self.sampleRate * 4)); number(UInt16(4)); number(UInt16(16))
        text("data"); number(byteCount)
        for (l, r) in zip(left, right) {
            number(Int16((l * Double(Int16.max)).rounded()))
            number(Int16((r * Double(Int16.max)).rounded()))
        }
        return data
    }
}

/// Plays sound effects. A value with a closure, like `Notifier`, so that tests stay silent.
struct SoundPlayer {
    var play: @MainActor (SoundEffect) -> Void

    static let silent = SoundPlayer(play: { _ in })

    static let system = SoundPlayer(play: { effect in
        Task {
            if Cache.sounds[effect] == nil {
                // Computing a chord takes a moment; do it off the main thread.
                let wave = await Task.detached { effect.waveFile() }.value
                Cache.sounds[effect] = NSSound(data: wave)
            }
            let sound = Cache.sounds[effect]
            sound?.stop()
            sound?.play()
        }
    })

    /// Keeps each sound alive while it plays and computes it only once.
    private enum Cache {
        static var sounds: [SoundEffect: NSSound] = [:]
    }
}
