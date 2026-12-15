import AVFoundation
import AVKit
import SwiftUI
import UIKit

/**
 Nerver: ten minutes a day of real listening, to a clip in the app. Only the time a clip plays in the open app, with the
 sound on, counts (see `ListeningMeter`). The material on gratitude and stoicism comes later; until then a breathing
 clip, six breaths a minute, is there to try with.
 */

// MARK: - Material

struct NerveSession: Identifiable, Equatable {
    enum Theme: String {
        case gratitude = "Tacksamhet"
        case stoicism = "Stoicism"
        case breathing = "Andning"

        var symbol: String {
            switch self {
            case .gratitude: "heart.text.square"
            case .stoicism: "building.columns"
            case .breathing: "wind"
            }
        }
    }

    let id: String
    let title: String
    let detail: String
    let theme: Theme
    /// nil until the material is in place.
    let url: URL?
    /// Starts again from the beginning at the end, for a short clip.
    var loops = false
    var isVideo = false

    var isReady: Bool { url != nil }

    /// Everything Nerver offers, in order. Add the gratitude and stoicism clips here, from the app or from a URL.
    static let library: [NerveSession] = [
        NerveSession(id: "andning-prov", title: "Lugn andning", detail: "Provklipp · in på fyra, ut på sex",
                     theme: .breathing, url: Bundle.main.url(forResource: "nerver-prov", withExtension: "m4a"), loops: true),
        NerveSession(id: "tacksamhet", title: "Tacksamhet", detail: "Kommer snart", theme: .gratitude, url: nil),
        NerveSession(id: "stoicism", title: "Stoicism", detail: "Kommer snart", theme: .stoicism, url: nil)
    ]
}

enum NervePalette {
    static let main = Color(red: 0.42, green: 0.33, blue: 0.70)
    static let light = Color(red: 0.66, green: 0.56, blue: 0.92)
    static let night = Color(red: 0.14, green: 0.12, blue: 0.27)
    static let dusk = Color(red: 0.30, green: 0.22, blue: 0.48)
}

// MARK: - Store

/// Listening time per day, kept on the phone. The test profile has a history of its own that is never saved.
@MainActor
final class NerveStore: ObservableObject {
    static let shared = NerveStore()
    private static let key = "nerver.listening.v1"

    @Published private(set) var log = ListeningDays()
    /// Seconds counted since the last publish; published every ten seconds and at every pause, so the pages behind the
    /// player do not redraw twice a second.
    private var pending: TimeInterval = 0
    private(set) var isBeta: Bool?
    private let calendar = Calendar.current

    private init() {}

    func use(beta: Bool) {
        guard isBeta != beta else { return }
        flush()
        isBeta = beta
        if beta {
            log = Self.testHistory(calendar: calendar)
        } else if let data = UserDefaults.standard.data(forKey: Self.key),
                  let saved = try? JSONDecoder().decode(ListeningDays.self, from: data) {
            log = saved
        } else {
            log = ListeningDays()
        }
    }

    /// Today's seconds, those not yet published included.
    var liveToday: TimeInterval { log.seconds(on: .now, calendar: calendar) + pending }
    var todayMinutes: Double { log.seconds(on: .now, calendar: calendar) / 60 }

    func add(_ seconds: TimeInterval) {
        guard seconds > 0 else { return }
        pending += seconds
        if pending >= 10 { flush() }
    }

    func flush() {
        guard pending > 0 else { return }
        var next = log
        next.add(pending, at: .now, calendar: calendar)
        pending = 0
        log = next
        if isBeta == false, let data = try? JSONEncoder().encode(next) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    /// Ten weeks of listening for the test profile: most days ten minutes or more, now and then a short day or none, a
    /// week off in the middle, five days in a row now and six minutes so far today.
    private static func testHistory(calendar: Calendar) -> ListeningDays {
        var log = ListeningDays()
        for back in 1..<70 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: .now)) else { continue }
            if (30..<37).contains(back) || back == 6 || back == 19 || back == 51 { continue }
            let minutes = back % 13 == 0 ? 6.5 : 10 + Double((back * 7) % 9)
            log.add(minutes * 60, at: day.addingTimeInterval(20 * 3600), calendar: calendar)
        }
        log.add(6 * 60, at: calendar.startOfDay(for: .now).addingTimeInterval(7 * 3600), calendar: calendar)
        return log
    }
}

// MARK: - Player

@MainActor
final class NervePlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var session: NerveSession?
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    /// Why time is not counted right now, if it is not.
    @Published private(set) var hold: String?

    private var meter = ListeningMeter()
    private var observer: Any?
    private var ending: NSObjectProtocol?
    private var store: NerveStore { .shared }
    var isActive = true {
        didSet { if !isActive { pause() } }
    }

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func play(_ session: NerveSession) {
        guard let url = session.url else { return }
        if self.session?.id != session.id {
            meter.reset()
            self.session = session
            position = 0
            duration = 0
            let item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
            if let ending { NotificationCenter.default.removeObserver(ending) }
            ending = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                            object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.ended() }
            }
            Task { [weak self] in
                let seconds = (try? await item.asset.load(.duration))?.seconds ?? 0
                if seconds.isFinite { self?.duration = seconds }
            }
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.isMuted = false
        player.play()
        isPlaying = true
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func toggle(_ session: NerveSession) {
        if isPlaying && self.session?.id == session.id { pause() } else { play(session) }
    }

    func pause() {
        player.pause()
        meter.reset()
        isPlaying = false
        hold = nil
        store.flush()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func back(_ seconds: Double = 15) {
        let target = max(player.currentTime().seconds - seconds, 0)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    func stop() {
        pause()
        player.replaceCurrentItem(with: nil)
        session = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func ended() {
        if session?.loops == true {
            player.seek(to: .zero)
            player.play()
        } else {
            pause()
            player.seek(to: .zero)
        }
    }

    /// Twice a second while the clip moves: how far it has come, and whether that half second counts.
    private func look() {
        let media = player.currentTime().seconds
        if media.isFinite { position = media }
        let volume = AVAudioSession.sharedInstance().outputVolume
        let playing = player.timeControlStatus == .playing && player.rate > 0
        let audible = !player.isMuted && player.volume > 0 && volume > 0.001
        hold = !playing || !isPlaying ? nil
            : !audible ? "Ljudet är avstängt. Höj volymen så räknas tiden."
            : !isActive ? "Räknas bara när appen är öppen."
            : nil
        let before = store.liveToday
        store.add(meter.tick(clock: ProcessInfo.processInfo.systemUptime, media: media,
                             listening: playing && audible && isActive))
        if before < ListeningMeter.goal && store.liveToday >= ListeningMeter.goal {
            store.flush()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}

// MARK: - Panel

/// The player at the top of the Nerver page: today's minutes towards ten, the clip and the material to choose from.
struct NervePanel: View {
    @StateObject private var player = NervePlayer()
    @ObservedObject private var store = NerveStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 12) {
            stage
            library
        }
        .onChange(of: scenePhase) { _, phase in player.isActive = phase == .active }
        .onDisappear { player.stop() }
    }

    // The dark card: the clip, today's count and the controls.
    private var stage: some View {
        let today = store.liveToday
        let progress = min(today / ListeningMeter.goal, 1)
        let session = player.session ?? NerveSession.library.first { $0.isReady }
        return VStack(spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("LYSSNA IDAG")
                    .font(.caption.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text(progress >= 1 ? "Dagens mål är nått" : "\(Self.clock((ListeningMeter.goal - today).rounded(.up))) kvar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(progress >= 1 ? NervePalette.light : .white.opacity(0.75))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            ZStack {
                if let session, session.isVideo, player.session == session {
                    PlayerSurface(player: player.player)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    BreathingOrb(position: player.position, playing: player.isPlaying, reduceMotion: reduceMotion)
                }
                ProgressArc(progress: progress)
                    .frame(width: 214, height: 214)
                    .allowsHitTesting(false)
            }
            .frame(height: 230)

            VStack(spacing: 2) {
                Text(Self.clock(today))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                Text("av 10 minuter idag")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .accessibilityElement(children: .combine)

            if let session {
                VStack(spacing: 6) {
                    ProgressView(value: player.duration > 0 && player.session == session
                                 ? min(player.position / player.duration, 1) : 0)
                        .tint(NervePalette.light)
                    HStack {
                        Text(session.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(player.session == session && player.duration > 0
                             ? "\(Self.clock(player.position)) / \(Self.clock(player.duration))" : session.detail)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                HStack(spacing: 34) {
                    Button { player.back() } label: {
                        Image(systemName: "gobackward.15")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white.opacity(player.session == nil ? 0.3 : 0.85))
                            .frame(width: 44, height: 44)
                    }
                    .disabled(player.session == nil)
                    .accessibilityLabel("15 sekunder bakåt")
                    Button { player.toggle(session) } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(NervePalette.night)
                            .frame(width: 68, height: 68)
                            .background(.white, in: Circle())
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(player.isPlaying ? "Pausa" : "Spela")
                    Color.clear.frame(width: 44, height: 44)
                }
            }

            Label(player.hold ?? "Bara riktig uppspelning med ljud räknas.",
                  systemImage: player.hold == nil ? "ear" : "speaker.slash.fill")
                .font(.caption2)
                .foregroundStyle(player.hold == nil ? .white.opacity(0.55) : Color(red: 1, green: 0.78, blue: 0.45))
                .frame(maxWidth: .infinity)
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [NervePalette.night, NervePalette.dusk], startPoint: .top, endPoint: .bottom))
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: player.isPlaying)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelLabel("Material")
            ForEach(NerveSession.library) { session in
                let current = player.session == session
                Button { player.toggle(session) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: session.theme.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(session.isReady ? .white : NervePalette.main.opacity(0.6))
                            .frame(width: 38, height: 38)
                            .background(session.isReady ? NervePalette.main : NervePalette.main.opacity(0.1),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(session.isReady ? GoalStyle.ink : .secondary)
                            Text(session.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if session.isReady {
                            Image(systemName: current && player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(NervePalette.main)
                        } else {
                            Image(systemName: "clock")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!session.isReady)
                if session != NerveSession.library.last { Divider() }
            }
        }
        .goalPanel()
    }

    /// "4:05".
    static func clock(_ seconds: Double) -> String {
        let whole = max(Int(seconds.rounded(.down)), 0)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

/// A circle that grows over four seconds and shrinks over six, in step with the breathing clip.
private struct BreathingOrb: View {
    let position: Double
    let playing: Bool
    let reduceMotion: Bool

    var body: some View {
        let cycle = position.truncatingRemainder(dividingBy: 10)
        let breath = cycle < 4 ? 0.5 - 0.5 * cos(.pi * cycle / 4) : 0.5 + 0.5 * cos(.pi * (cycle - 4) / 6)
        let scale = playing && !reduceMotion ? 0.62 + 0.38 * breath : 0.8
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [NervePalette.light.opacity(0.55), NervePalette.main.opacity(0.0)],
                                     center: .center, startRadius: 10, endRadius: 110))
                .scaleEffect(scale * 1.15)
            Circle()
                .fill(LinearGradient(colors: [NervePalette.light, NervePalette.main], startPoint: .top, endPoint: .bottom))
                .frame(width: 128, height: 128)
                .scaleEffect(scale)
                .shadow(color: NervePalette.light.opacity(0.5), radius: 18)
            if playing {
                Text(cycle < 4 ? "Andas in" : "Andas ut")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
            }
        }
        .animation(.linear(duration: 0.5), value: scale)
        .animation(.easeInOut(duration: 0.4), value: cycle < 4)
        .accessibilityHidden(true)
    }
}

/// Today's ten minutes as a thin ring around the clip.
private struct ProgressArc: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: 5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(LinearGradient(colors: [NervePalette.light, .white], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.linear(duration: 0.5), value: progress)
    }
}

/// A video clip without the system's controls, so the time can only be listened to, not skipped.
private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        view.playerLayer.player = player
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
