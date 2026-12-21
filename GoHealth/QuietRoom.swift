import Foundation

/**
 Whether the room is quiet enough for Grounding, from the microphone's sound level. The sound is weighted as the ear hears
 it (A-weighting), so a fan's rumble counts less than voices. The levels are the phone's own, not calibrated decibels:
 the limit lies between a quiet room and someone talking. Foundation only, so the tests can run it with swiftc.
 */
struct QuietMeter {
    /// The loudest that still is quiet, in dB below the loudest the microphone can take.
    static let limit = -62.0
    /// How long it must stay quiet, in seconds.
    static let hold = 3.0
    /// The levels the ring around the head shows, from nothing to its fullest.
    private static let range = -86.0 ... -26.0

    /// The level now: it rises at once and falls slowly, so pauses between words are not silence.
    private(set) var level = QuietMeter.range.lowerBound
    /// Seconds in a row under the limit.
    private(set) var quietFor = 0.0
    private(set) var measured = 0.0

    mutating func add(_ decibels: Double, seconds: Double) {
        guard seconds > 0 else { return }
        let heard = decibels.isFinite ? decibels : -160
        level = max(heard, level - 24 * seconds)
        if measured == 0 { level = heard }
        measured += seconds
        quietFor = level <= Self.limit ? quietFor + seconds : 0
    }

    var isUnderLimit: Bool { measured > 0 && level <= Self.limit }
    var isQuiet: Bool { quietFor >= Self.hold }
    /// How far the wait for silence has come, 0 to 1.
    var progress: Double { min(quietFor / Self.hold, 1) }

    /// The level from 0 to 1 for the picture, and where the limit lies on the same scale.
    var loudness: Double { Self.share(level) }
    static let calm = share(limit)
    private static func share(_ level: Double) -> Double {
        min(max((level - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }
}

/// A-weighting (IEC 61672) as three second-order filters, for any sample rate.
struct AWeighting {
    private struct Section {
        var b0, b1, b2, a1, a2: Double
        var z1 = 0.0, z2 = 0.0

        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private var sections: [Section]

    init(sampleRate: Double) {
        let k = 2 * sampleRate
        let w = [20.598997, 107.65265, 737.86223, 12194.217].map { 2 * Double.pi * $0 }
        /// (n2 s² + n0) / ((s + p)(s + q)) by the bilinear transform.
        func section(_ n2: Double, _ n0: Double, _ p: Double, _ q: Double) -> Section {
            let a0 = k * k + (p + q) * k + p * q
            return Section(b0: (n2 * k * k + n0) / a0, b1: 2 * (n0 - n2 * k * k) / a0, b2: (n2 * k * k + n0) / a0,
                           a1: 2 * (p * q - k * k) / a0, a2: (k * k - (p + q) * k + p * q) / a0)
        }
        // 2 dB so that 1 kHz is left as it is.
        let gain = pow(10, 2.0 / 20)
        sections = [section(gain, 0, w[0], w[0]), section(1, 0, w[1], w[2]), section(0, w[3] * w[3], w[3], w[3])]
    }

    /// The level of a stretch of sound in dB, 0 for a square wave as loud as it can be.
    mutating func level(_ sound: UnsafeBufferPointer<Float>) -> Double {
        guard !sound.isEmpty else { return -160 }
        var sum = 0.0
        for sample in sound {
            var value = Double(sample)
            for index in sections.indices { value = sections[index].run(value) }
            sum += value * value
        }
        return 10 * log10(max(sum / Double(sound.count), 1e-16))
    }
}
