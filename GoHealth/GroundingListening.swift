import AVFoundation
import AVKit
import SwiftUI
import UIKit

/**
 Grounding: ten minutes a day of real listening, to a clip in the app. Only the time a clip plays in the open app, with the
 sound on, counts (see `ListeningMeter`). As the minutes fill, five parts of the brain light up in the hologram on top
 (`BrainHologram`). The material on gratitude and stoicism comes later; until then a breathing clip, six breaths a
 minute, is there to try with.
 */

// MARK: - Material

struct GroundingSession: Identifiable, Equatable {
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

    /// Everything Grounding offers, in order. Add the gratitude and stoicism clips here, from the app or from a URL.
    static let library: [GroundingSession] = [
        GroundingSession(id: "andning-prov", title: "Lugn andning", detail: "Provklipp · in på fyra, ut på sex",
                     theme: .breathing, url: Bundle.main.url(forResource: "nerver-prov", withExtension: "m4a"), loops: true),
        GroundingSession(id: "tacksamhet", title: "Tacksamhet", detail: "Kommer snart", theme: .gratitude, url: nil),
        GroundingSession(id: "stoicism", title: "Stoicism", detail: "Kommer snart", theme: .stoicism, url: nil)
    ]
}

enum GroundingPalette {
    static let main = Color(red: 0.42, green: 0.33, blue: 0.70)
    static let light = Color(red: 0.66, green: 0.56, blue: 0.92)
    /// The magenta of the avatar on Hem.
    static let accent = Color(red: 0.73, green: 0.20, blue: 0.47)
}

// MARK: - Store

/// Listening time per day, kept on the phone. The test profile has a history of its own that is never saved.
@MainActor
final class GroundingStore: ObservableObject {
    static let shared = GroundingStore()
    /// Named from when the goal was called Nerver; kept so the time already listened stays.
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
final class GroundingPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var session: GroundingSession?
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    /// When `position` was read, so the brain can breathe smoothly between reads.
    @Published private(set) var positionDate = Date()
    @Published private(set) var duration: Double = 0
    /// Why time is not counted right now, if it is not.
    @Published private(set) var hold: String?

    private var meter = ListeningMeter()
    private var observer: Any?
    private var ending: NSObjectProtocol?
    private var store: GroundingStore { .shared }
    var isActive = true {
        didSet { if !isActive { pause() } }
    }

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func play(_ session: GroundingSession) {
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

    func toggle(_ session: GroundingSession) {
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
        if media.isFinite {
            position = media
            positionDate = Date()
        }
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
        // A tap each time a part of the brain lights up, and a bigger one at the goal.
        let step = ListeningMeter.goal / Double(BrainRegion.allCases.count)
        if before < ListeningMeter.goal && store.liveToday >= ListeningMeter.goal {
            store.flush()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if before < ListeningMeter.goal, Int(store.liveToday / step) > Int(before / step) {
            store.flush()
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }
}

// MARK: - Panel

/// The top of the Grounding page: the brain lighting up as today's ten minutes fill, the clip to listen to, what each
/// part does, what grounding is, and the material.
struct GroundingPanel: View {
    @StateObject private var player = GroundingPlayer()
    @ObservedObject private var store = GroundingStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: BrainRegion?

    private var accent: Color { GroundingPalette.accent }

    var body: some View {
        let today = store.liveToday
        let progress = min(today / ListeningMeter.goal, 1)
        VStack(spacing: 12) {
            hero(today: today, progress: progress)
            regions(today: today, progress: progress)
            about
            library
        }
        .onChange(of: scenePhase) { _, phase in player.isActive = phase == .active }
        .onDisappear { player.stop() }
    }

    // The brain, the bar of four parts and the player.
    private func hero(today: TimeInterval, progress: Double) -> some View {
        let lit = BrainRegion.allCases.filter { $0.activation(progress) >= 1 }.count
        let all = BrainRegion.allCases.count
        let session = player.session ?? GroundingSession.library.first { $0.isReady }
        let breathing: (position: Double, at: Date)? = player.isPlaying && player.session?.theme == .breathing
            ? (player.position, player.positionDate) : nil
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Din hjärna idag")
                Spacer()
                Text(lit == all ? "Alla aktiva" : "\(lit) av \(all) aktiva")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(lit == all ? accent : .secondary)
                    .contentTransition(.numericText())
            }

            ZStack {
                RadialGradient(colors: [accent.opacity(0.10), accent.opacity(0)], center: .center,
                               startRadius: 0, endRadius: 220)
                if let session, session.isVideo, player.session == session {
                    PlayerSurface(player: player.player)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    BrainHologram(progress: progress, breathing: breathing, selected: $selected)
                }
            }
            .frame(height: 390)
            .padding(.horizontal, -6)

            VStack(spacing: 8) {
                GroundingBar(progress: progress)
                HStack(alignment: .lastTextBaseline) {
                    HStack(alignment: .lastTextBaseline, spacing: 5) {
                        Text(Self.clock(today))
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("av 10 min")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(progress >= 1 ? "Dagens mål är nått" : "\(Self.clock((ListeningMeter.goal - today).rounded(.up))) kvar")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(progress >= 1 ? accent : .secondary)
                        .monospacedDigit()
                }
            }

            if let session { controls(session) }

            Label(player.hold ?? "Bara riktig uppspelning med ljud räknas.",
                  systemImage: player.hold == nil ? "ear" : "speaker.slash.fill")
                .font(.caption2)
                .foregroundStyle(player.hold == nil ? Color.secondary : Color(red: 0.80, green: 0.42, blue: 0.05))
                .frame(maxWidth: .infinity)
        }
        .goalPanel()
    }

    private func controls(_ session: GroundingSession) -> some View {
        let current = player.session == session
        return HStack(spacing: 14) {
            Button { player.toggle(session) } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(LinearGradient(colors: [accent.opacity(0.85), accent], startPoint: .top, endPoint: .bottom),
                                in: Circle())
                    .shadow(color: accent.opacity(0.3), radius: 8, y: 3)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(player.isPlaying ? "Pausa" : "Spela")
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(session.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(current && player.duration > 0
                         ? "\(Self.clock(player.position)) / \(Self.clock(player.duration))"
                         : session.detail.components(separatedBy: " · ").first ?? session.detail)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ProgressView(value: current && player.duration > 0 ? min(player.position / player.duration, 1) : 0)
                    .tint(accent)
            }
            Button { player.back() } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(player.session == nil ? Color.secondary.opacity(0.4) : GoalStyle.ink)
                    .frame(width: 40, height: 44)
            }
            .disabled(player.session == nil)
            .accessibilityLabel("15 sekunder bakåt")
        }
    }

    // The four parts: a row to choose from and what the chosen one does.
    private func regions(today: TimeInterval, progress: Double) -> some View {
        let shown = selected ?? BrainRegion.allCases.first { $0.activation(progress) < 1 } ?? .insula
        let color = BrainRenderer.color(shown.rgb)
        let activation = shown.activation(progress)
        return VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Det du tränar")
            HStack(spacing: 0) {
                ForEach(BrainRegion.allCases) { region in
                    chip(region, progress: progress, shown: region == shown)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: shown.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(shown.role.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.7)
                        .foregroundStyle(color)
                    Text(shown.title)
                        .font(.headline)
                    Text(shown.text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Label(regionStatus(shown, activation: activation, today: today),
                          systemImage: activation >= 1 ? "checkmark.circle.fill" : "clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(activation >= 1 ? color : .secondary)
                        .padding(.top, 2)
                }
            }
            .id(shown)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
        .animation(.easeInOut(duration: 0.25), value: shown)
        .goalPanel()
    }

    private func chip(_ region: BrainRegion, progress: Double, shown: Bool) -> some View {
        let activation = region.activation(progress)
        let color = BrainRenderer.color(region.rgb)
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) { selected = selected == region ? nil : region }
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(activation >= 1 ? color : color.opacity(0.1))
                    Circle()
                        .trim(from: 0, to: activation)
                        .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(-3)
                    Image(systemName: region.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(activation >= 1 ? .white : color)
                }
                .frame(width: 40, height: 40)
                .overlay { if shown { Circle().strokeBorder(GoalStyle.ink.opacity(0.7), lineWidth: 1.5).padding(-7) } }
                Text(region.short)
                    .font(.system(size: 10, weight: shown ? .semibold : .regular))
                    .foregroundStyle(shown ? GoalStyle.ink : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(region.title), \(BrainRenderer.status(region, activation))")
        .accessibilityAddTraits(shown ? .isSelected : [])
    }

    private func regionStatus(_ region: BrainRegion, activation: Double, today: TimeInterval) -> String {
        if activation >= 1 { return region == .amygdala ? "Larmet är dämpat idag" : "Aktiv idag" }
        let left = Double(region.rawValue + 1) * ListeningMeter.goal / Double(BrainRegion.allCases.count) - today
        return "Tänds om \(Self.clock(left.rounded(.up))) lyssning"
    }

    /// One colour for each sense in 5-4-3-2-1: the four parts' own, then amber.
    private static let senseColors: [SIMD3<Float>] = BrainRegion.allCases.map(\.rgb) + [[0.86, 0.52, 0.14]]

    // What grounding is, short, with the 5-4-3-2-1 exercise.
    private var about: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelLabel("Vad är grounding?")
            Text("Att förankra sig i nuet genom kroppen och sinnena. Du flyttar uppmärksamheten från oro och tankar till det du ser, hör och känner just nu, som fötterna mot golvet. Det kan dämpa stresspåslaget och väcka kroppens broms.")
                .font(.footnote)
                .foregroundStyle(GoalStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(Array([("5", "ser"), ("4", "känner"), ("3", "hör"), ("2", "luktar"), ("1", "smakar")].enumerated()),
                        id: \.offset) { index, item in
                    VStack(spacing: 1) {
                        Text(item.0)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(BrainRenderer.color(Self.senseColors[index]))
                        Text(item.1)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .accessibilityElement(children: .combine)
            Text("Övningen 5-4-3-2-1: lägg märke till fem saker du ser, fyra du känner, tre du hör, två du luktar och en du smakar.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .goalPanel()
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelLabel("Material")
            ForEach(GroundingSession.library) { session in
                let current = player.session == session
                Button { player.toggle(session) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: session.theme.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(session.isReady ? .white : accent.opacity(0.5))
                            .frame(width: 38, height: 38)
                            .background(session.isReady ? accent : accent.opacity(0.08),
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
                                .foregroundStyle(accent)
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
                if session != GroundingSession.library.last { Divider() }
            }
            Text("Hjärnbilden är en illustration av områden som grounding riktar sig mot, inte en mätning av din hjärna.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .goalPanel()
    }

    /// "4:05".
    static func clock(_ seconds: Double) -> String {
        let whole = max(Int(seconds.rounded(.down)), 0)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

/// Today's ten minutes as five parts, one per part of the brain, each filling over its two minutes.
struct GroundingBar: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 4) {
            ForEach(BrainRegion.allCases) { region in
                let color = BrainRenderer.color(region.rgb)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.14))
                        Capsule()
                            .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geometry.size.width * region.activation(progress))
                    }
                }
                .frame(height: 8)
            }
        }
        .animation(.easeOut(duration: 0.5), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grounding idag: \(Int((progress * 100).rounded())) procent")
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
