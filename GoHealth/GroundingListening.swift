import AVFoundation
import SwiftUI
import UIKit

/**
 Grounding: one sound a day, chosen by the app and heard from start to end: a chapter of "Stoicism morning discipline" or
 ten minutes of white noise (see `GroundingSound`). It plays in full screen, after three steps that help the listener
 settle (`GroundingSessionView`). Only the time it plays in the open app, with the sound on, counts (see
 `ListeningMeter`), and only listening on from what was already heard moves it forward. As it goes, the four parts of the
 brain it works on light up in the hologram on top (`BrainHologram`); each sound leans on some of them, as gratitude and
 white noise on the vagus nerve. After white noise the page shows whether the pulse fell (`PulseEffect`).
 */

// MARK: - Material

extension GroundingChapter {
    /// What the chapter is about, in a word.
    var theme: String {
        switch number {
        case 0: "Vila"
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
    /// pictures and intentions on the prefrontal cortex. The closing goes over all of them. White noise leaves nothing to
    /// listen for, which rests the alarm and the nerve.
    var focus: [BrainRegion] {
        switch number {
        case 0: [.vagus, .amygdala]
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

    /// The sound in the app, when the build has it: they come with Debug builds made where they are.
    var url: URL? { Bundle.main.url(forResource: file, withExtension: "m4a", subdirectory: "GroundingAudio") }
    var isReady: Bool { url != nil }
}

enum GroundingPalette {
    static let main = Color(red: 0.55, green: 0.29, blue: 0.86)
    static let light = Color(red: 0.83, green: 0.58, blue: 0.98)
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
    private static let runsKey = "grounding.runs.v1"

    /// What the pages show: published every ten seconds of listening and at every pause, so the pages behind the
    /// player do not redraw twice a second.
    @Published private(set) var log = ListeningDays()
    /// The times white noise was heard for long enough to say something about the pulse, oldest first.
    @Published private(set) var runs: [GroundingRun] = []
    /// What each did to the pulse, where there are readings enough.
    @Published private(set) var effects: [UUID: PulseEffect] = [:]
    /// Apple Hälsa's readings for the runs without enough of their own.
    private(set) var healthPulse: [UUID: [PulseSample]] = [:]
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
        effects = [:]
        healthPulse = [:]
        if beta {
            live = Self.testHistory(calendar: calendar)
            runs = Self.testRuns(live, calendar: calendar)
        } else if let data = UserDefaults.standard.data(forKey: Self.key),
                  let saved = try? JSONDecoder().decode(ListeningDays.self, from: data) {
            live = saved
        } else {
            live = ListeningDays()
        }
        if !beta {
            runs = UserDefaults.standard.data(forKey: Self.runsKey)
                .flatMap { try? JSONDecoder().decode([GroundingRun].self, from: $0) } ?? []
        }
        for run in runs { effects[run.id] = run.effect() }
        log = live
        unpublished = 0
    }

    /// Today against the goal of the day's sound, 0 to 1, up to the last look.
    var progress: Double { min(live.value(on: .now, calendar: calendar), 1) }

    /// How far into the chapter today's listening has come, up to the last look.
    func reach(_ chapter: GroundingChapter) -> Double { live.reach(chapter.id, on: .now, calendar: calendar) }

    /// What today's goal is to hear: the app's choice, or the other when the build lacks it.
    var choice: GroundingSound {
        let choice = live.choice(on: .now, calendar: calendar)
        let noise = GroundingChapter.whiteNoise.isReady, stoic = GroundingChapter.all.contains(where: \.isReady)
        return choice == .noise && !noise && stoic ? .stoic : choice == .stoic && !stoic && noise ? .noise : choice
    }

    /// Today's sound: the white noise, or the chapter heard to the end today, before that the one to go on with.
    var today: GroundingChapter {
        choice == .noise ? .whiteNoise
            : live.finished(on: .now, calendar: calendar).last ?? GroundingChapter.next(live, now: .now, calendar: calendar)
    }

    func add(_ seconds: TimeInterval, heard: ClosedRange<Double>?, in chapter: GroundingChapter) {
        guard seconds > 0 else { return }
        live.settle(choice, on: .now, calendar: calendar)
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

    // MARK: Pulse

    /// Keeps a run, or its longer version, and what it did to the pulse. The latest thirty stay.
    func save(_ run: GroundingRun) {
        guard run.isLongEnough else { return }
        runs = Array((runs.filter { $0.id != run.id } + [run]).sorted { $0.start < $1.start }.suffix(30))
        effects[run.id] = run.effect(healthPulse[run.id] ?? [])
        if isBeta == false, let data = try? JSONEncoder().encode(runs) {
            UserDefaults.standard.set(data, forKey: Self.runsKey)
        }
    }

    /// The white noise begun a moment ago, to go on with.
    var openRun: GroundingRun? {
        guard let run = runs.last, Date.now.timeIntervalSince(run.end) < GroundingRun.longestPause else { return nil }
        return run
    }

    /// Looks in Apple Hälsa for the pulse during the latest runs that had no sensor of their own: a watch may write it
    /// long after the sound ended.
    func judge(with health: HealthStore) async {
        for run in runs.suffix(7) where effects[run.id] == nil {
            let pulse = await health.freshPulse(from: run.span.lowerBound, to: run.span.upperBound)
            guard !pulse.isEmpty else { continue }
            healthPulse[run.id] = pulse
            if let effect = run.effect(pulse) { effects[run.id] = effect }
        }
    }

    /// Everything Grounding has saved on this iPhone, when the account is deleted.
    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.key)
        UserDefaults.standard.removeObject(forKey: Self.runsKey)
        PulseLink.forgetSensor()
        guard isBeta != true else { return }
        live = ListeningDays()
        log = live
        runs = []
        effects = [:]
        healthPulse = [:]
    }

    /// White noise on the test profile's mornings, with a pulse that most often calms down.
    private static func testRuns(_ log: ListeningDays, calendar: Calendar) -> [GroundingRun] {
        var random = SplitMix(seed: 0x6272_7573)
        let days = log.days(calendar: calendar).filter {
            $0.value >= 1 && log.choice(on: $0.date, calendar: calendar) == .noise && !calendar.isDateInToday($0.date)
        }
        return days.suffix(7).enumerated().map { index, day in
            let start = day.date.addingTimeInterval(7 * 3600)
            var run = GroundingRun(start: start, end: start.addingTimeInterval(GroundingChapter.whiteNoise.duration))
            let first = Double(random.next(63, 69)), fall = [6.0, 7, 1, 8, 5, -1, 7][index % 7]
            for at in stride(from: -30.0, through: 600, by: 5) {
                let bpm = first - fall * (1 - exp(-max(at, 0) / 170)) + 1.3 * sin(at / 1.7) + Double(random.next(-0.8, 0.8))
                run.add(PulseSample(date: start.addingTimeInterval(at), bpm: bpm))
            }
            return run
        }
    }

    /// Ten weeks of mornings for the test profile: most days the day's sound to the end, now and then two thirds of it
    /// or none, a week off in the middle, and today 60 %.
    private static func testHistory(calendar: Calendar) -> ListeningDays {
        var log = ListeningDays()
        let start = calendar.startOfDay(for: .now)
        func listen(_ day: Date, _ share: Double) {
            let morning = day.addingTimeInterval(7 * 3600)
            let choice = GroundingSound.choice(on: morning, calendar: calendar)
            let sound = choice == .noise ? .whiteNoise : GroundingChapter.next(log, now: morning, calendar: calendar)
            log.settle(choice, on: morning, calendar: calendar)
            log.hear(sound.id, 0...(sound.duration * share), at: morning, calendar: calendar)
            log.add(sound.duration * share, at: morning, calendar: calendar)
        }
        for back in (1..<70).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -back, to: start) else { continue }
            if (30..<37).contains(back) || back == 6 || back == 19 || back == 51 { continue }
            listen(day, back % 13 == 0 ? 0.66 : 1)
        }
        listen(start, 0.6)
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
    /// The sound has played to its end.
    @Published private(set) var hasEnded = false
    /// The white noise being heard, with the pulse so far.
    private(set) var run: GroundingRun?
    /// The pulse of the last minute before the sound starts.
    private var early: [PulseSample] = []

    private var meter = ListeningMeter()
    private var observer: Any?
    private var ending: NSObjectProtocol?
    private var interruptions: [NSObjectProtocol] = []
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
        // Headphones taken off or a call: the sound stops, and so does the count.
        interruptions = [
            NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                        == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                MainActor.assumeIsolated { self?.pause() }
            },
            NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                        == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { self?.pause() }
            }
        ]
    }

    /// A reading of the pulse, before or while the sound plays.
    func beat(_ sample: PulseSample) {
        if isPlaying, run != nil {
            run?.add(sample)
        } else if !isPlaying {
            early = early.filter { sample.date.timeIntervalSince($0.date) < 60 } + [sample]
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
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: chapter.sound == .noise ? .default : .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        if chapter.sound == .noise, run == nil || Date.now.timeIntervalSince(run!.end) >= GroundingRun.longestPause {
            var fresh = store.openRun ?? GroundingRun(start: .now)
            early.forEach { fresh.add($0) }
            run = fresh
        }
        hasEnded = false
        player.isMuted = false
        player.play()
        isPlaying = true
        hold = nil
        silentSince = nil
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
        if let run { store.save(run) }
    }

    func back(_ seconds: Double = 15) {
        seek(max(player.currentTime().seconds - seconds, 0))
    }

    func stop() {
        pause()
        player.replaceCurrentItem(with: nil)
        chapter = nil
        position = 0
        interruptions.forEach(NotificationCenter.default.removeObserver)
        interruptions = []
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
        hasEnded = true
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
        let heard = meter.tick(clock: clock, media: media, listening: playing && audible && isActive)
        store.add(heard, heard: meter.heard, in: chapter)
        if heard > 0 { run?.hear(until: .now) }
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

/// The Grounding page: the brain lighting up as today's sound is heard, the way into listening, what the pulse did under
/// white noise, what each part of the brain does and why listening helps it, and all the sounds.
struct GroundingPanel: View {
    @ObservedObject var health: HealthStore
    @ObservedObject private var store = GroundingStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: BrainRegion?
    /// The sound open in full screen.
    @State private var session: GroundingChapter?
    /// When the listener last got ready; going on a moment later starts at once.
    @State private var ready: Date?

    private var accent: Color { GroundingPalette.accent }

    var body: some View {
        let today = store.today
        VStack(spacing: 12) {
            hero(today, progress: min(store.log.value(on: .now, calendar: .current), 1))
            if !store.runs.isEmpty { GroundingPulsePanel(store: store) }
            regions(today)
            library(today)
        }
        .fullScreenCover(item: $session) { chapter in
            GroundingSessionView(chapter: chapter, health: health, ready: $ready)
        }
        .task(id: "\(store.runs.last?.id.uuidString ?? "") \(scenePhase == .active) \(session == nil)") {
            if scenePhase == .active && session == nil { await store.judge(with: health) }
        }
    }

    private func open(_ chapter: GroundingChapter) {
        guard chapter.isReady else { return }
        session = chapter
    }

    // The brain, the bar of four parts and today's sound.
    private func hero(_ chapter: GroundingChapter, progress: Double) -> some View {
        let lit = BrainRegion.allCases.filter { $0.activation(progress) >= 1 }.count
        let all = BrainRegion.allCases.count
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

            GroundingBar(progress: progress)
            today(chapter, progress: progress)
        }
        .goalPanel()
    }

    // Today's sound: one large button that opens it in full screen.
    private func today(_ chapter: GroundingChapter, progress: Double) -> some View {
        let reach = store.reach(chapter)
        let done = progress >= 1
        let left = chapter.isFinished(reach) ? chapter.duration : chapter.duration - reach
        return Button { open(chapter) } label: {
            HStack(spacing: 16) {
                Image(systemName: "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(x: 2)
                    .frame(width: 68, height: 68)
                    .background(LinearGradient(colors: [GroundingPalette.light, GroundingPalette.main], startPoint: .top, endPoint: .bottom),
                                in: Circle())
                    .shadow(color: GroundingPalette.main.opacity(0.3), radius: 9, y: 3)
                    .opacity(chapter.isReady ? 1 : 0.4)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dagens ljud".uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(GroundingPalette.main)
                    Text(chapter.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(GoalStyle.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)
                    Label(!chapter.isReady ? "Saknas i den här versionen" : done ? "Klart idag"
                          : reach > 0 && !chapter.isFinished(reach) ? "\(Self.clock(left.rounded(.up))) kvar" : Self.clock(left),
                          systemImage: done ? "checkmark.circle.fill" : "clock")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(done ? GroundingPalette.main : .secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!chapter.isReady)
        .accessibilityLabel("Spela dagens ljud, \(chapter.title)")
    }

    // The four parts as an explanation: a row to choose from, what the chosen one does, why listening helps it and
    // the sounds that lean on it. Today's sound shows its main part.
    private func regions(_ chapter: GroundingChapter) -> some View {
        let shown = selected ?? chapter.focus.first ?? .vagus
        let color = BrainRenderer.color(shown.rgb)
        // The sounds that lean on it first; the closing goes over all four.
        let chapters = GroundingChapter.all.filter { $0.focus.first == shown && $0.focus.count < BrainRegion.allCases.count }
        return VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Det du tränar")
            HStack(spacing: 0) {
                ForEach(BrainRegion.allCases) { region in
                    chip(region, shown: region == shown)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: shown.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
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
                    }
                    Text(shown.listening)
                        .font(.footnote)
                        .foregroundStyle(GoalStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !chapters.isEmpty {
                        Label("Mest i " + (GroundingChapter.whiteNoise.focus.first == shown ? "white noise och " : "")
                              + (chapters.count == 1 ? "kapitlet om " : "kapitlen om ")
                              + Self.list(chapters.map { $0.theme.lowercased() }), systemImage: "headphones")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .id(shown)
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.25), value: shown)
        .goalPanel()
    }

    private func chip(_ region: BrainRegion, shown: Bool) -> some View {
        let color = BrainRenderer.color(region.rgb)
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) { selected = region }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: region.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(shown ? .white : color)
                    .frame(width: 40, height: 40)
                    .background(shown ? color : color.opacity(0.1), in: Circle())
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
        .accessibilityLabel(region.title)
        .accessibilityAddTraits(shown ? .isSelected : [])
    }

    // White noise and the nine chapters, each with what it is about and the parts it leans on. Today's is marked.
    private func library(_ today: GroundingChapter) -> some View {
        let missing = !GroundingChapter.all.contains { $0.isReady }
        return VStack(alignment: .leading, spacing: 10) {
            PanelLabel("Alla ljud")
            row(.whiteNoise, isToday: today == .whiteNoise)
            Divider()
            ForEach(GroundingChapter.all) { chapter in
                row(chapter, isToday: today == chapter)
                if chapter != GroundingChapter.all.last { Divider() }
            }
            Text(missing
                 ? "Ljudet finns inte i den här versionen av appen."
                 : "Appen väljer dagens ljud. Kapitlen är på engelska. Hjärnbilden är en illustration, inte en mätning.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .goalPanel()
    }

    private func row(_ chapter: GroundingChapter, isToday: Bool) -> some View {
        let reach = store.reach(chapter)
        let done = chapter.isFinished(reach)
        let detail = done ? "Lyssnat idag"
            : reach > 0 ? "\(Self.clock(reach)) av \(Self.clock(chapter.duration)) idag"
            : "\(Self.clock(chapter.duration)) · \(chapter.theme)"
        return Button { open(chapter) } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(done ? accent : accent.opacity(chapter.isReady ? 0.1 : 0.05))
                    Group {
                        if done {
                            Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        } else if chapter.sound == .noise {
                            Image(systemName: "waveform").font(.system(size: 16, weight: .semibold))
                        } else {
                            Text("\(chapter.number)").font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                    }
                    .foregroundStyle(accent.opacity(chapter.isReady ? 1 : 0.5))
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(chapter.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(chapter.isReady ? GoalStyle.ink : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if isToday {
                            Text("Idag")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(GroundingPalette.main, in: Capsule())
                        }
                    }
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
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!chapter.isReady)
        .accessibilityLabel("\(chapter.sound == .noise ? "" : "Kapitel \(chapter.number), ")\(chapter.title), \(detail)\(isToday ? ", dagens ljud" : "")")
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

/// Today's chapter as four parts, one per part of the brain, each filling over its quarter of the chapter.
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
                            .frame(width: geometry.size.width * Self.fill(region, progress))
                    }
                }
                .frame(height: 8)
            }
        }
        .animation(.easeOut(duration: 0.5), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grounding idag: \(Int((progress * 100).rounded())) procent")
    }

    /// How much of the part's quarter is heard, 0 to 1.
    static func fill(_ region: BrainRegion, _ progress: Double) -> Double {
        min(max(progress * Double(BrainRegion.allCases.count) - Double(region.rawValue), 0), 1)
    }
}
