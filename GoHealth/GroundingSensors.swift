import AVFoundation
import CoreBluetooth
import SwiftUI

/**
 What Grounding in full screen listens to: whether headphones are on, how loud the room is and the pulse. The microphone
 only gives a level, ten times a second and only while the room is checked; no sound is kept or sent.
 */

// MARK: - Headphones

@MainActor
final class HeadphoneWatch: ObservableObject {
    @Published private(set) var isConnected = false
    private var observer: Any?

    /// Follows what the sound comes out of from now on.
    func start() {
        // The route is the one for playing, not what another part of the app last asked for.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        isConnected = Self.inUse
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isConnected = Self.inUse }
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    private static var inUse: Bool {
        let headphones: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { headphones.contains($0.portType) }
    }
}

// MARK: - The room

/// How loud the room is, from the phone's own microphone.
@MainActor
final class RoomListener: ObservableObject {
    enum State { case off, asking, measuring, unavailable }

    @Published private(set) var state = State.off
    @Published private(set) var meter = QuietMeter()
    /// The loudness of late for the ring, 0 to 1, newest first.
    private(set) var levels: [Double] = []
    private let microphone = RoomMicrophone()
    /// Goes up at every stop, so a start that is still asking does not open the microphone afterwards.
    private var round = 0

    func start() async {
        guard state == .off || state == .unavailable else { return }
        round += 1
        let mine = round
        state = .asking
        meter = QuietMeter()
        levels = []
        guard await AVAudioApplication.requestRecordPermission() else {
            if mine == round { state = .unavailable }
            return
        }
        guard mine == round else { return }
        let opened = await microphone.open { [weak self] level, seconds in
            Task { @MainActor in self?.hear(level, seconds, mine) }
        }
        guard mine == round else { return }
        state = opened ? .measuring : .unavailable
    }

    /// Closes the microphone; the sound can play once this returns.
    func stop() async {
        round += 1
        state = .off
        await microphone.close()
    }

    private func hear(_ level: Double, _ seconds: Double, _ from: Int) {
        guard from == round, state != .off else { return }
        meter.add(level, seconds: seconds)
        levels = Array(([meter.loudness] + levels).prefix(24))
    }
}

/// The microphone on a queue of its own, since opening it takes a moment.
private final class RoomMicrophone: @unchecked Sendable {
    /// The filter remembers the sound from one stretch to the next.
    private final class Ear {
        var filter: AWeighting
        /// The first moments hold the click of the microphone opening.
        var skipped = 0.0
        init(_ rate: Double) { filter = AWeighting(sampleRate: rate) }
    }

    private let queue = DispatchQueue(label: "se.hemlakare.gohealth.room")
    private var engine: AVAudioEngine?

    func open(_ heard: @escaping @Sendable (Double, Double) -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.begin(heard)) }
        }
    }

    func close() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.end()
                continuation.resume()
            }
        }
    }

    private func begin(_ heard: @escaping @Sendable (Double, Double) -> Void) -> Bool {
        end()
        let session = AVAudioSession.sharedInstance()
        do {
            // As the microphone hears it, without the phone turning quiet sounds up; from the phone, not the headphones.
            try session.setCategory(.record, mode: .measurement)
            // The tap that says it is quiet comes while the microphone is still open.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
            if let own = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try? session.setPreferredInput(own)
            }
            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { return false }
            let ear = Ear(format.sampleRate)
            engine.inputNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format) { buffer, _ in
                guard let sound = buffer.floatChannelData, buffer.frameLength > 0 else { return }
                let level = ear.filter.level(UnsafeBufferPointer(start: sound[0], count: Int(buffer.frameLength)))
                let seconds = Double(buffer.frameLength) / format.sampleRate
                ear.skipped += seconds
                if ear.skipped > 0.35 { heard(level, seconds) }
            }
            self.engine = engine
            engine.prepare()
            try engine.start()
            return true
        } catch {
            end()
            return false
        }
    }

    private func end() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }
}

// MARK: - Pulse

/// The pulse every second from a watch or a strap that sends it over Bluetooth, as a Garmin watch does when it broadcasts
/// its heart rate. The nearest one is used and remembered. The test profile has a made-up pulse that calms down.
@MainActor
final class PulseLink: NSObject, ObservableObject {
    /// Beats a minute now; nil without a sensor.
    @Published private(set) var bpm: Double?
    var onBeat: ((PulseSample) -> Void)?

    private static let service = CBUUID(string: "180D")
    private static let measurement = CBUUID(string: "2A37")
    private static let remembered = "grounding.pulse.sensor"
    /// A sensor further away than about two metres may be someone else's.
    private static let nearest = -72

    private var central: CBCentralManager?
    private var sensor: CBPeripheral?
    private var found: [UUID: (sensor: CBPeripheral, strength: Int)] = [:]
    private var choosing: Task<Void, Never>?
    private var silence: Task<Void, Never>?
    private var made: Task<Void, Never>?

    func start(beta: Bool) {
        if beta {
            guard made == nil else { return }
            made = Task { [weak self] in
                let began = Date.now
                while !Task.isCancelled {
                    self?.take(Self.madeUp(Date.now.timeIntervalSince(began)))
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        } else if central == nil {
            // Asks for Bluetooth the first time.
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else {
            search()
        }
    }

    func stop() {
        made?.cancel()
        made = nil
        choosing?.cancel()
        choosing = nil
        silence?.cancel()
        if let central, central.state == .poweredOn {
            central.stopScan()
            if let sensor { central.cancelPeripheralConnection(sensor) }
        }
        central = nil
        sensor = nil
        found = [:]
        bpm = nil
    }

    private func take(_ value: Double) {
        if bpm != value { bpm = value }
        onBeat?(PulseSample(date: .now, bpm: value))
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { self?.bpm = nil }
        }
    }

    /// From 68 down towards 60 over a few minutes, rising and falling with the breath.
    private static func madeUp(_ time: Double) -> Double {
        (60 + 8 * exp(-time / 90) + 1.6 * sin(time * 2 * .pi / 10) + Double.random(in: -0.6...0.6)).rounded()
    }

    // MARK: Bluetooth

    private func search() {
        guard let central, central.state == .poweredOn, sensor == nil else { return }
        // One that is already connected to the phone does not announce itself.
        if let known = central.retrieveConnectedPeripherals(withServices: [Self.service]).first {
            connect(known)
            return
        }
        found = [:]
        central.scanForPeripherals(withServices: [Self.service])
    }

    private func connect(_ peripheral: CBPeripheral) {
        choosing?.cancel()
        choosing = nil
        central?.stopScan()
        sensor = peripheral
        peripheral.delegate = self
        central?.connect(peripheral)
    }

    private func discovered(_ peripheral: CBPeripheral, strength: Int) {
        guard sensor == nil, strength < 0, strength >= Self.nearest else { return }
        found[peripheral.identifier] = (peripheral, strength)
        if peripheral.identifier.uuidString == UserDefaults.standard.string(forKey: Self.remembered) {
            connect(peripheral)
        } else if choosing == nil {
            // A moment for others to be heard, so the nearest is chosen.
            choosing = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled, let self, let best = found.values.max(by: { $0.strength < $1.strength }) else { return }
                connect(best.sensor)
            }
        }
    }

    private func lost(_ peripheral: CBPeripheral) {
        guard peripheral.identifier == sensor?.identifier else { return }
        sensor = nil
        bpm = nil
        search()
    }

    private func received(_ data: Data?, from peripheral: CBPeripheral) {
        guard peripheral.identifier == sensor?.identifier, let data, let value = PulsePacket.bpm([UInt8](data)) else { return }
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.remembered)
        take(value)
    }

    static func forgetSensor() { UserDefaults.standard.removeObject(forKey: remembered) }
}

// The central works on the main queue, so its calls come there.
extension PulseLink: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn { search() } else { sensor = nil; bpm = nil }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi: NSNumber) {
        let strength = rssi.intValue
        MainActor.assumeIsolated { discovered(peripheral, strength: strength) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { peripheral.discoverServices([Self.service]) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { lost(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { lost(peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for service in peripheral.services ?? [] where service.uuid == Self.service {
                peripheral.discoverCharacteristics([Self.measurement], for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for characteristic in service.characteristics ?? [] where characteristic.uuid == Self.measurement {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let data = characteristic.value
        MainActor.assumeIsolated { received(data, from: peripheral) }
    }
}
