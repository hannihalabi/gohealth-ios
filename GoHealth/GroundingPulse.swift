import Foundation

/**
 Whether the white noise calmed the pulse. The pulse is followed closely while it plays: every second from a watch or a
 strap that sends it over Bluetooth, and with whatever the watch writes to Apple Hälsa, also afterwards. The pulse as the
 sound starts is set against the pulse in its last minutes. A lower one is a sign, not proof, that the vagus nerve slowed
 the heart. Foundation only, so the tests can run it with swiftc (together with PulseMinutes.swift).
 */
struct PulseEffect: Equatable {
    enum Verdict { case lowered, unchanged, raised }

    let before: Double
    let after: Double

    /// Beats a minute the pulse must move to count as a change: about what a watch on the wrist can be off by.
    static let limit = 3.0

    /// Whole beats, negative when the pulse fell.
    var change: Int { Int(after.rounded()) - Int(before.rounded()) }
    var verdict: Verdict {
        change <= -Int(Self.limit) ? .lowered : change >= Int(Self.limit) ? .raised : .unchanged
    }

    /// The effect from readings in any order; nil while there are too few on either side. The middle one of the readings
    /// is used, so a single odd one does not decide.
    ///
    /// Before is the first minute and the one before it, when the listener already sits still, so sitting down is not
    /// taken for calm. After is the last three minutes, at most a third. With few readings, from a watch that only writes
    /// to Apple Hälsa, both reach further out.
    init?(from start: Date, to end: Date, _ samples: [PulseSample]) {
        let length = end.timeIntervalSince(start)
        guard length >= GroundingRun.shortest else { return nil }
        let ordered = samples.filter { $0.bpm > 25 && $0.bpm < 240 }.sorted { $0.date < $1.date }
        func readings(_ from: Date, _ to: Date) -> [Double] {
            ordered.filter { $0.date >= from && $0.date <= to }.map(\.bpm)
        }
        let last = min(length / 3, 180)
        var before = readings(start.addingTimeInterval(-60), start.addingTimeInterval(60))
        if before.count < 3 { before = readings(start.addingTimeInterval(-600), start.addingTimeInterval(min(length / 4, 120))) }
        var after = readings(end.addingTimeInterval(-last), end)
        if after.count < 3 { after = readings(end.addingTimeInterval(-max(last, length / 2 - 1)), end.addingTimeInterval(60)) }
        guard before.count >= 2, after.count >= 2 else { return nil }
        self.before = Self.middle(before)
        self.after = Self.middle(after)
    }

    init(before: Double, after: Double) {
        self.before = before
        self.after = after
    }

    private static func middle(_ values: [Double]) -> Double {
        let sorted = values.sorted(), half = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[half - 1] + sorted[half]) / 2 : sorted[half]
    }
}

/// One time the white noise was heard, with the pulse taken over Bluetooth while it played.
struct GroundingRun: Codable, Equatable, Identifiable {
    struct Beat: Codable, Equatable {
        /// Seconds from the start; below zero while getting ready.
        let at: Double
        let bpm: Double
    }

    let id: UUID
    let start: Date
    private(set) var end: Date
    private(set) var beats: [Beat] = []

    /// A shorter listening says nothing about the pulse.
    static let shortest: TimeInterval = 180
    /// A longer pause makes the rest a listening of its own.
    static let longestPause: TimeInterval = 600
    /// The closest two kept readings are, so ten minutes stay small.
    static let spacing: TimeInterval = 3

    init(id: UUID = UUID(), start: Date, end: Date? = nil) {
        self.id = id
        self.start = start
        self.end = end ?? start
    }

    var length: TimeInterval { end.timeIntervalSince(start) }
    var isLongEnough: Bool { length >= Self.shortest }

    mutating func hear(until date: Date) { end = max(end, date) }

    mutating func add(_ sample: PulseSample) {
        let at = sample.date.timeIntervalSince(start)
        guard at >= -120, at - (beats.last?.at ?? -.infinity) >= Self.spacing else { return }
        beats.append(Beat(at: (at * 10).rounded() / 10, bpm: sample.bpm.rounded()))
    }

    var samples: [PulseSample] { beats.map { PulseSample(date: start.addingTimeInterval($0.at), bpm: $0.bpm) } }

    /// The run's own readings when there are enough of them, otherwise with Apple Hälsa's.
    func readings(_ health: [PulseSample]) -> [PulseSample] {
        let own = samples
        return own.count >= 20 ? own : (own + health).sorted { $0.date < $1.date }
    }

    func effect(_ health: [PulseSample] = []) -> PulseEffect? { PulseEffect(from: start, to: end, readings(health)) }

    /// From when to when Apple Hälsa's readings matter.
    var span: ClosedRange<Date> { start.addingTimeInterval(-600)...end.addingTimeInterval(60) }
}

/// The Bluetooth standard's Heart Rate Measurement, as Garmin's broadcast and every chest strap send it.
enum PulsePacket {
    static func bpm(_ bytes: [UInt8]) -> Double? {
        guard let flags = bytes.first else { return nil }
        // A sensor that knows it has no contact with the skin sends numbers that mean nothing.
        if flags & 0b100 != 0 && flags & 0b010 == 0 { return nil }
        let bpm: Int
        if flags & 1 == 0 {
            guard bytes.count >= 2 else { return nil }
            bpm = Int(bytes[1])
        } else {
            guard bytes.count >= 3 else { return nil }
            bpm = Int(bytes[1]) | Int(bytes[2]) << 8
        }
        return (26..<240).contains(bpm) ? Double(bpm) : nil
    }
}
