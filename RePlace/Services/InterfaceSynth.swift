import Accelerate
import Foundation

/// The sounds of the buttons: soft wooden taps, brushes of air and two floating chords in a
/// small, dark room. Each is a short recipe of struck notes and filtered noise, computed into
/// samples instead of being shipped as a file.
nonisolated enum InterfaceSynth {
    /// A partial of a struck note: frequency ratio, level and the time it takes to die away.
    typealias Partial = (ratio: Double, level: Double, decay: Double)

    // Instruments
    static let marimba: [Partial] = [(1, 1, 0.32), (3.93, 0.12, 0.06), (9.2, 0.03, 0.02)]
    static let glass: [Partial] = [(1, 1, 0.9), (2.01, 0.28, 0.55), (3.02, 0.1, 0.3), (5.4, 0.04, 0.12)]
    static let pad: [Partial] = [(1, 1, 0.75), (1.5, 0.35, 0.6), (2, 0.18, 0.45), (1.003, 0.6, 0.7)]

    // A calm scale (D major pentatonic), so that everything fits together.
    static let a3 = 110.0, d4 = 146.83, e4 = 164.81, fs4 = 185.0, a4 = 220.0, d5 = 293.66, fs5 = 369.99

    /// A struck note.
    struct Strike {
        var frequency: Double
        var partials: [Partial]
        var volume = 0.05
        var attack = 0.004
        var delay = 0.0
        var glide = 1.0       // the pitch moves to this factor
        var send = 0.5        // share that goes into the room
        var pan = 0.0
        var cutoff = 4000.0
    }

    /// Filtered noise: air, paper, cloth.
    struct Air {
        var from: Double
        var to: Double
        var q = 0.7
        var volume = 0.03
        var attack = 0.05
        var duration = 0.35
        var delay = 0.0
        var send = 0.4
        var pan = 0.0         // moves from -pan to pan
        var lowpass = true    // otherwise a band-pass
    }

    struct Recipe {
        var strikes: [Strike]
        var air: [Air] = []
    }

    // MARK: Rendering

    private static let rate = Double(SoundEffect.sampleRate)
    /// Overall loudness.
    private static let master = 1.4
    private static let silence = 0.0001
    /// Every sound begins after this short moment of silence.
    private static let lead = 0.005

    private struct Stereo {
        var left: [Double]
        var right: [Double]

        init(count: Int) {
            left = [Double](repeating: 0, count: count)
            right = left
        }
    }

    /// Left and right channel, samples between -1 and 1.
    static func render(_ recipe: Recipe) -> (left: [Double], right: [Double]) {
        let ends = recipe.strikes.map { strike in
            strike.delay + strike.attack + (strike.partials.map(\.decay).max() ?? 0)
        } + recipe.air.map { $0.delay + $0.duration }
        let count = Int(((ends.max() ?? 0) + lead + 0.8) * rate)

        var dry = Stereo(count: count)
        var wet = Stereo(count: count)
        for strike in recipe.strikes {
            add(samples(of: strike, count: count), pan: { _ in strike.pan }, send: strike.send, to: &dry, and: &wet)
        }
        for (number, air) in recipe.air.enumerated() {
            let start = lead + air.delay
            add(samples(of: air, count: count, seed: UInt64(number + 7)),
                pan: { air.pan == 0 ? 0 : -air.pan + 2 * air.pan * min(max(($0 - start) / air.duration, 0), 1) },
                send: air.send, to: &dry, and: &wet)
        }

        let room = makeRoom()
        let echoLeft = convolve(wet.left, with: room.left)
        let echoRight = convolve(wet.right, with: room.right)

        // A warm overall tone: the highs are rounded off a little.
        var toneLeft = Biquad(), toneRight = Biquad()
        toneLeft.lowpass(2600, decibels: 0.5)
        toneRight.lowpass(2600, decibels: 0.5)
        let fade = 0.25 * rate
        var result = Stereo(count: count)
        for i in 0..<count {
            let gain = master * min(Double(count - 1 - i) / fade, 1)
            result.left[i] = toneLeft.process(dry.left[i] + echoLeft[i] * 0.26) * gain
            result.right[i] = toneRight.process(dry.right[i] + echoRight[i] * 0.26) * gain
        }
        return (result.left, result.right)
    }

    /// Places one mono source in the stereo picture, directly and into the room.
    private static func add(_ source: [Double], pan: (Double) -> Double, send: Double,
                            to dry: inout Stereo, and wet: inout Stereo) {
        for (i, value) in source.enumerated() where value != 0 {
            let position = pan(Double(i) / rate)
            // Equal power panning; a source in the middle stays at full level on both sides.
            let angle = (position + 1) * .pi / 4
            let left = position == 0 ? value : value * cos(angle)
            let right = position == 0 ? value : value * sin(angle)
            dry.left[i] += left
            dry.right[i] += right
            wet.left[i] += left * send
            wet.right[i] += right * send
        }
    }

    private static func ramp(from: Double, to: Double, _ share: Double) -> Double {
        from * pow(to / from, min(max(share, 0), 1))
    }

    private static func samples(of strike: Strike, count: Int) -> [Double] {
        var mix = [Double](repeating: 0, count: count)
        let start = lead + strike.delay
        let first = Int(start * rate)
        for partial in strike.partials {
            var phase = 0.0
            let slide = min(partial.decay, 0.25)
            let last = min(count, first + Int((strike.attack + partial.decay + 0.05) * rate))
            for i in first..<max(first, last) {
                let time = Double(i - first) / rate
                let level = time < strike.attack
                    ? ramp(from: silence, to: partial.level, time / strike.attack)
                    : ramp(from: partial.level, to: silence, (time - strike.attack) / partial.decay)
                mix[i] += sin(phase) * level * strike.volume
                phase += 2 * .pi * ramp(from: 1, to: strike.glide, time / slide) * strike.frequency * partial.ratio / rate
            }
        }
        // The note gets duller while it fades.
        var filter = Biquad()
        let dull = max(300, strike.cutoff * 0.35)
        for i in first..<count {
            if (i - first) % 32 == 0 {
                filter.lowpass(ramp(from: strike.cutoff, to: dull, Double(i - first) / rate / 0.6), decibels: 1)
            }
            mix[i] = filter.process(mix[i])
        }
        return mix
    }

    private static func samples(of air: Air, count: Int, seed: UInt64) -> [Double] {
        var mix = [Double](repeating: 0, count: count)
        var noise = Noise(seed: seed)
        var filter = Biquad()
        let first = Int((lead + air.delay) * rate)
        let last = min(count, first + Int(air.duration * rate))
        for i in first..<max(first, last) {
            let time = Double(i - first) / rate
            if (i - first) % 32 == 0 {
                let frequency = ramp(from: air.from, to: air.to, time / air.duration)
                if air.lowpass { filter.lowpass(frequency, decibels: air.q) } else { filter.bandpass(frequency, q: air.q) }
            }
            let level = time < air.attack
                ? ramp(from: silence, to: air.volume, time / air.attack)
                : ramp(from: air.volume, to: silence, (time - air.attack) / max(air.duration - air.attack, 0.001))
            mix[i] = filter.process(noise.next()) * level
        }
        return mix
    }

    // MARK: Room

    /// A small, dark room: noise that dies away within 1.4 s and gets duller while doing so.
    private static func makeRoom() -> (left: [Double], right: [Double]) {
        let length = Int(1.4 * rate)
        var noise = Noise(seed: 3)
        var channels: [[Double]] = []
        for _ in 0..<2 {
            var data = [Double](repeating: 0, count: length)
            var last = 0.0
            for i in 0..<length {
                let share = Double(i) / Double(length)
                let smooth = 0.25 + 0.7 * share
                last = last * smooth + noise.next() * (1 - smooth)
                data[i] = last * pow(1 - share, 3.2) * 2.2
            }
            channels.append(data)
        }
        // The same level matching that a browser applies to an impulse response.
        let energy = channels.reduce(0) { sum, channel in channel.reduce(sum) { $0 + $1 * $1 } }
        let scale = 0.00125 / max((energy / Double(2 * length)).squareRoot(), 0.000125)
        return (channels[0].map { $0 * scale }, channels[1].map { $0 * scale })
    }

    /// The first `signal.count` samples of the convolution, computed with a Fourier transform.
    private static func convolve(_ signal: [Double], with impulse: [Double]) -> [Double] {
        let needed = signal.count + impulse.count
        let log2n = vDSP_Length(Int.bitWidth - (needed - 1).leadingZeroBitCount)
        let size = 1 << Int(log2n)
        guard let setup = vDSP_create_fftsetupD(log2n, FFTRadix(kFFTRadix2)) else { return signal.map { _ in 0 } }
        defer { vDSP_destroy_fftsetupD(setup) }

        func transform(_ real: inout [Double], _ imaginary: inout [Double], _ direction: Int32) {
            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { i in
                    var split = DSPDoubleSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    vDSP_fft_zipD(setup, &split, 1, log2n, FFTDirection(direction))
                }
            }
        }
        func padded(_ values: [Double]) -> [Double] { values + [Double](repeating: 0, count: size - values.count) }

        var aReal = padded(signal), aImaginary = [Double](repeating: 0, count: size)
        var bReal = padded(impulse), bImaginary = aImaginary
        transform(&aReal, &aImaginary, Int32(kFFTDirection_Forward))
        transform(&bReal, &bImaginary, Int32(kFFTDirection_Forward))
        for i in 0..<size {
            let real = aReal[i] * bReal[i] - aImaginary[i] * bImaginary[i]
            aImaginary[i] = aReal[i] * bImaginary[i] + aImaginary[i] * bReal[i]
            aReal[i] = real
        }
        transform(&aReal, &aImaginary, Int32(kFFTDirection_Inverse))
        return aReal.prefix(signal.count).map { $0 / Double(size) }
    }

    // MARK: Building blocks

    /// A second order filter, as in the usual audio cookbook.
    private struct Biquad {
        private var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
        private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        mutating func lowpass(_ frequency: Double, decibels: Double) {
            let w = 2 * .pi * frequency / InterfaceSynth.rate
            let alpha = sin(w) / (2 * pow(10, decibels / 20))
            set((1 - cos(w)) / 2, 1 - cos(w), (1 - cos(w)) / 2, w, alpha)
        }

        mutating func bandpass(_ frequency: Double, q: Double) {
            let w = 2 * .pi * frequency / InterfaceSynth.rate
            let alpha = sin(w) / (2 * q)
            set(alpha, 0, -alpha, w, alpha)
        }

        private mutating func set(_ n0: Double, _ n1: Double, _ n2: Double, _ w: Double, _ alpha: Double) {
            let a0 = 1 + alpha
            (b0, b1, b2, a1, a2) = (n0 / a0, n1 / a0, n2 / a0, -2 * cos(w) / a0, (1 - alpha) / a0)
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
    }

    /// Repeatable noise between -1 and 1, so that a sound is the same every time.
    private struct Noise {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed &* 0x9E37_79B9_7F4A_7C15
        }

        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 52) - 1
        }
    }
}
