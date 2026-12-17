import AVFoundation
import SwiftUI
import UIKit

/**
 Grounding: one chapter a day of "Stoicism morning discipline", heard from start to end (see `GroundingChapter`). Only
 the time a chapter plays in the open app, with the sound on, counts (see `ListeningMeter`), and only listening on from
 what was already heard moves it forward. As the chapter goes, the four parts of the brain it works on light up in the
 hologram on top (`BrainHologram`); each chapter leans on some of them, as gratitude on the vagus nerve.
 */

// MARK: - Material

extension GroundingChapter {
    /// What the chapter is about, in a word.
    var theme: String {
        switch number {
        case 1: "Morgonen"
        case 2: "Tacksamhet"
        case 3: "Självprat"
        case 4: "Kroppen"
        case 5: "Fokus"
        case 6: "Visualisering"
        case 7: "Stillhet"
        case 8: "Avsikt"
        default: "Sammanfattning"
        }
    }

    /// The parts of the brain the chapter leans on most, the main one first: gratitude and stillness on the vagus
    /// nerve's calm, kind words to oneself and stillness on the amygdala's alarm, the body on the insula, and focus,
    /// pictures and intentions on the prefrontal cortex. The closing goes over all of them.
    var focus: [BrainRegion] {
        switch number {
        case 1: [.prefrontal]
        case 2: [.vagus, .prefrontal]
        case 3: [.amygdala, .prefrontal]
        case 4: [.insula, .vagus]
        case 5: [.prefrontal, .amygdala]
        case 6: [.prefrontal]
        case 7: [.amygdala, .vagus, .insula]
        case 8: [.prefrontal]
        default: BrainRegion.allCases
        }
    }

    /// The sound in the app, when the build has it: the chapters come with Debug builds made where they are.
    var url: URL? { Bundle.main.url(forResource: file, withExtension: "m4a", subdirectory: "GroundingAudio") }
    var isReady: Bool { url != nil }
}

enum GroundingPalette {
    static let main = Color(red: 0.42, green: 0.33, blue: 0.70)
    static let light = Color(red: 0.66, green: 0.56, blue: 0.92)
    /// The magenta of the avatar on Hem.
    static let accent = Color(red: 0.73, green: 0.20, blue: 0.47)
}

// MARK: - Store

/// Listening per day, kept on the phone. The test profile has a history of its own that is never saved.
@MainActor
final class GroundingStore: ObservableObject {
    static let shared = GroundingStore()
    /// Named from when the goal was called Nerver; kept so the time already listened stays.
    private static let key = "nerver.listening.v1"

    /// What the pages show: published every ten seconds of listening and at every pause, so the pages behind the
    /// player do not redraw twice a second.
    @Published private(set) var log = ListeningDays()
    /// Up to the player's last look.
    private var live = ListeningDays()
    private var unpublished: TimeInterval = 0
    private(set) var isBeta: Bool?
    private let calendar = Calendar.current

    private init() {}

    func use(beta: Bool) {
        guard isBeta != beta else { return }
        flush()
        isBeta = beta
        if beta {
            live = Self.testHistory(calendar: calendar)
        } else if let data = UserDefaults.standard.data(forKey: Self.key),
                  let saved = try? JSONDecoder().decode(ListeningDays.self, from: data) {
            live = saved
        } else {
            live = ListeningDays()
        }
        log = live
        unpublished = 0
    }

    /// Today against the goal of one chapter, 0 to 1, up to the last look.
    var progress: Double { min(live.value(on: .now, calendar: calendar), 1) }

    /// How far into the chapter today's listening has come, up to the last look.
    func reach(_ chapter: GroundingChapter) -> Double { live.reach(chapter.id, on: .now, calendar: calendar) }

    /// The chapter to listen to now.
    var next: GroundingChapter { GroundingChapter.next(live, now: .now, calendar: calendar) }

    func add(_ seconds: TimeInterval, heard: ClosedRange<Double>?, in chapter: GroundingChapter) {
        guard seconds > 0 else { return }
        live.add(seconds, at: .now, calendar: calendar)
        if let heard { live.hear(chapter.id, heard, at: .now, calendar: calendar) }
        unpublished += seconds
        if unpublished >= 10 { flush() }
    }

    func flush() {
        unpublished = 0
        guard live != log else { return }
        log = live
        if isBeta == false, let data = try? JSONEncoder().encode(live) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    /// Ten weeks of mornings for the test profile: most days the next chapter to the end, now and then two thirds of
    /// one or none, a week off in the middle, and today 60 % of the next.
    private static func testHistory(calendar: Calendar) -> ListeningDays {
        var log = ListeningDays()
        let start = calendar.startOfDay(for: .now)
        for back in (1..<70).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -back, to: start) else { continue }
            if (30..<37).contains(back) || back == 6 || back == 19 || back == 51 { continue }
            let morning = day.addingTimeInterval(7 * 3600)
            let chapter = GroundingChapter.next(log, now: morning, calendar: calendar)
            let heard = back % 13 == 0 ? chapter.duration * 0.66 : chapter.duration
            log.hear(chapter.id, 0...heard, at: morning, calendar: calendar)
            log.add(heard, at: morning, calendar: calendar)
        }
        let morning = start.addingTimeInterval(7 * 3600)
        let today = GroundingChapter.next(log, now: morning, calendar: calendar)
        log.hear(today.id, 0...(today.duration * 0.6), at: morning, calendar: calendar)
        log.add(today.duration * 0.6, at: morning, calendar: calendar)
        return log
    }
}

// MARK: - Player

@MainActor
final class GroundingPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var chapter: GroundingChapter?
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    /// Why time is not counted right now, if it is not.
    @Published private(set) var hold: String?

    private var meter = ListeningMeter()
    private var observer: Any?
    private var ending: NSObjectProtocol?
    /// Since when the chapter has played without being heard.
    private var silentSince: TimeInterval?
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

    /// Plays the chapter from where today's listening of it stopped, a moment before; a finished one from the start.
    func play(_ chapter: GroundingChapter) {
        guard let url = chapter.url else { return }
        let reach = store.reach(chapter)
        let resume = chapter.isFinished(reach) ? 0 : max(reach - 2, 0)
        if self.chapter != chapter {
            meter.reset()
            self.chapter = chapter
            let item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
            if let ending { NotificationCenter.default.removeObserver(ending) }
            ending = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                            object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.ended() }
            }
            seek(resume)
        } else if !chapter.isFinished(reach), player.currentTime().seconds > reach + ListeningDays.join {
            // Further on than was heard: back to where the listening stopped.
            seek(resume)
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.isMuted = false
        player.play()
        isPlaying = true
        hold = nil
        silentSince = nil
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func toggle(_ chapter: GroundingChapter) {
        if isPlaying && self.chapter == chapter { pause() } else { play(chapter) }
    }

    func pause() {
        player.pause()
        meter.reset()
        isPlaying = false
        hold = nil
        silentSince = nil
        store.flush()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func back(_ seconds: Double = 15) {
        seek(max(player.currentTime().seconds - seconds, 0))
    }

    func stop() {
        pause()
        player.replaceCurrentItem(with: nil)
        chapter = nil
        position = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func seek(_ seconds: Double) {
        meter.reset()
        position = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func ended() {
        pause()
        seek(0)
    }

    /// Twice a second while the chapter moves: how far it has come, and whether that half second counts.
    private func look() {
        guard let chapter else { return }
        let media = player.currentTime().seconds
        if media.isFinite { position = media }
        let clock = ProcessInfo.processInfo.systemUptime
        let volume = AVAudioSession.sharedInstance().outputVolume
        let playing = player.timeControlStatus == .playing && player.rate > 0
        let audible = !player.isMuted && player.volume > 0 && volume > 0.001
        // A chapter playing unheard pauses after a moment, so the listening carries on from where it was heard.
        if isPlaying && playing && !audible {
            if let since = silentSince, clock - since >= 2 {
                pause()
                hold = "Pausat: ljudet är avstängt. Höj volymen och spela igen."
                return
            }
            silentSince = silentSince ?? clock
        } else {
            silentSince = nil
        }
        if isPlaying {
            hold = !playing ? nil
                : !audible ? "Ljudet är avstängt. Höj volymen så räknas tiden."
                : !isActive ? "Räknas bara när appen är öppen."
                : nil
        }
        let before = store.progress
        store.add(meter.tick(clock: clock, media: media, listening: playing && audible && isActive),
                  heard: meter.heard, in: chapter)
        // A tap each time a part of the brain lights up, and a bigger one at the goal.
        let after = store.progress
        let parts = Double(BrainRegion.allCases.count)
        if before < 1 && after >= 1 {
            store.flush()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if Int(after * parts) > Int(before * parts) {
            store.flush()
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }
}

// MARK: - Panel

/// The top of the Grounding page: the brain lighting up as today's chapter is heard, the player, what each part does
/// and which chapters lean on it, what grounding is, and the chapters.
struct GroundingPanel: View {
    @StateObject private var player = GroundingPlayer()
    @ObservedObject private var store = GroundingStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: BrainRegion?

    private var accent: Color { GroundingPalette.accent }

    var body: some View {
        let progress = store.progress
        let chapter = player.chapter ?? store.next
        VStack(spacing: 12) {
            hero(chapter, progress: progress)
            regions(chapter, progress: progress)
            about
            library
        }
        .onChange(of: scenePhase) { _, phase in player.isActive = phase == .active }
        .onDisappear { player.stop() }
    }

    /// Plays or pauses, and turns the brain to the part the chapter leans on most when it starts.
    private func toggle(_ chapter: GroundingChapter) {
        let starts = !(player.isPlaying && player.chapter == chapter)
        player.toggle(chapter)
        if starts && player.isPlaying {
            withAnimation(.easeInOut(duration: 0.25)) { selected = chapter.focus.first }
        }
    }

    // The brain, the bar of four parts and the player.
    private func hero(_ chapter: GroundingChapter, progress: Double) -> some View {
        let lit = BrainRegion.allCases.filter { $0.activation(progress) >= 1 }.count
        let all = BrainRegion.allCases.count
        let reach = store.reach(chapter)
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
                BrainHologram(progress: progress, selected: $selected)
            }
            .frame(height: 390)
            .padding(.horizontal, -6)

            VStack(spacing: 8) {
                GroundingBar(progress: progress)
                HStack(alignment: .lastTextBaseline) {
                    HStack(alignment: .lastTextBaseline, spacing: 5) {
                        Text(Self.clock(reach))
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("av \(Self.clock(chapter.duration))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(progress >= 1 ? "Dagens mål är nått"
                         : "\(Self.clock((chapter.duration - reach).rounded(.up))) kvar av kapitlet")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(progress >= 1 ? accent : .secondary)
                        .monospacedDigit()
                }
            }

            controls(chapter, reach: reach)

            Label(player.hold ?? "Ett helt kapitel om dagen, med ljud, fyller målet.",
                  systemImage: player.hold == nil ? "ear" : "speaker.slash.fill")
                .font(.caption2)
                .foregroundStyle(player.hold == nil ? Color.secondary : Color(red: 0.80, green: 0.42, blue: 0.05))
                .frame(maxWidth: .infinity)
        }
        .goalPanel()
    }

    private func controls(_ chapter: GroundingChapter, reach: Double) -> some View {
        let current = player.chapter == chapter
        let at = current ? player.position : chapter.isFinished(reach) ? 0 : reach
        return HStack(spacing: 14) {
            Button { toggle(chapter) } label: {
                Image(systemName: current && player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(LinearGradient(colors: [accent.opacity(0.85), accent], startPoint: .top, endPoint: .bottom),
                                in: Circle())
                    .shadow(color: accent.opacity(0.3), radius: 8, y: 3)
                    .opacity(chapter.isReady ? 1 : 0.4)
                    .contentTransition(.symbolEffect(.replace))
            }
            .disabled(!chapter.isReady)
            .accessibilityLabel(current && player.isPlaying ? "Pausa" : "Spela kapitel \(chapter.number)")
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kapitel \(chapter.number) · \(chapter.theme)".uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(accent)
                        Text(chapter.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Text(chapter.isReady ? "\(Self.clock(at)) / \(Self.clock(chapter.duration))" : "Saknas")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ProgressView(value: min(at / chapter.duration, 1))
                    .tint(accent)
            }
            Button { player.back() } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(current ? GoalStyle.ink : Color.secondary.opacity(0.4))
                    .frame(width: 40, height: 44)
            }
            .disabled(!current)
            .accessibilityLabel("15 sekunder bakåt")
        }
    }

    // The four parts: a row to choose from, what the chosen one does and the chapters that lean on it.
    private func regions(_ chapter: GroundingChapter, progress: Double) -> some View {
        let shown = selected ?? BrainRegion.allCases.first { $0.activation(progress) < 1 } ?? .insula
        let color = BrainRenderer.color(shown.rgb)
        let activation = shown.activation(progress)
        // The chapters that lean on it first; the closing goes over all four.
        let chapters = GroundingChapter.all.filter { $0.focus.first == shown && $0.focus.count < BrainRegion.allCases.count }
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
                    Label((chapters.count == 1 ? "Mest i kapitlet om " : "Mest i kapitlen om ")
                          + Self.list(chapters.map { $0.theme.lowercased() }), systemImage: "headphones")
                        .font(.caption)
                        .foregroundStyle(GoalStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    Label(regionStatus(shown, activation: activation, chapter: chapter),
                          systemImage: activation >= 1 ? "checkmark.circle.fill" : "clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(activation >= 1 ? color : .secondary)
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

    /// When the part lights up: after its quarter of the chapter.
    private func regionStatus(_ region: BrainRegion, activation: Double, chapter: GroundingChapter) -> String {
        if activation >= 1 { return region == .amygdala ? "Larmet är dämpat idag" : "Aktiv idag" }
        let share = Double(region.rawValue + 1) / Double(BrainRegion.allCases.count)
        let left = max(share * chapter.duration - store.reach(chapter), 0)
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

    // The nine chapters, each with what it is about and the parts it leans on.
    private var library: some View {
        let missing = !GroundingChapter.all.contains { $0.isReady }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                PanelLabel("Stoisk morgondisciplin")
                Spacer()
                Text("9 kapitel · engelska")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(GroundingChapter.all) { chapter in
                row(chapter)
                if chapter != GroundingChapter.all.last { Divider() }
            }
            Text(missing
                 ? "Ljudet finns inte i den här versionen av appen."
                 : "Hjärnbilden är en illustration av områden som kapitlen riktar sig mot, inte en mätning av din hjärna.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .goalPanel()
    }

    private func row(_ chapter: GroundingChapter) -> some View {
        let current = player.chapter == chapter
        let reach = store.reach(chapter)
        let done = chapter.isFinished(reach)
        let detail = done ? "Lyssnat idag"
            : reach > 0 ? "\(Self.clock(reach)) av \(Self.clock(chapter.duration)) idag"
            : "\(Self.clock(chapter.duration)) · \(chapter.theme)"
        return Button { toggle(chapter) } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(done ? accent : accent.opacity(chapter.isReady ? 0.1 : 0.05))
                    if done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Text("\(chapter.number)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(accent.opacity(chapter.isReady ? 1 : 0.5))
                    }
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(chapter.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(chapter.isReady ? GoalStyle.ink : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    HStack(spacing: 6) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(done ? accent : .secondary)
                            .monospacedDigit()
                        HStack(spacing: 3) {
                            ForEach(chapter.focus) { region in
                                Circle().fill(BrainRenderer.color(region.rgb)).frame(width: 6, height: 6)
                            }
                        }
                    }
                }
                Spacer()
                if chapter.isReady {
                    Image(systemName: current && player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!chapter.isReady)
        .accessibilityLabel("Kapitel \(chapter.number), \(chapter.title), \(detail)")
    }

    /// "4:05".
    static func clock(_ seconds: Double) -> String {
        let whole = max(Int(seconds.rounded(.down)), 0)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }

    /// "morgonen, fokus och avsikt".
    static func list(_ words: [String]) -> String {
        guard words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " och " + words[words.count - 1]
    }
}

/// Today's chapter as four parts, one per part of the brain, each filling over its quarter.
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
