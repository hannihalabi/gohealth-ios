import AVFoundation
import SwiftUI

/**
 Grounding in full screen, almost without words. Three steps before the sound: the headphones on, the light down and the
 eyes closed, and the room quiet, which the microphone checks. Each goes on by itself, so the listener can keep the eyes
 shut; the button is for going on sooner. While the sound plays the screen goes nearly black. After white noise comes
 what it did to the pulse, followed every second when the watch sends it.
 */
struct GroundingSessionView: View {
    let chapter: GroundingChapter
    @ObservedObject var health: HealthStore
    /// When the listener last got ready.
    @Binding var ready: Date?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var player = GroundingPlayer()
    @StateObject private var headphones = HeadphoneWatch()
    @StateObject private var room = RoomListener()
    @StateObject private var pulse = PulseLink()
    @ObservedObject private var store = GroundingStore.shared

    @State private var step: ListenerStep?
    @State private var since = Date.now
    /// The head as the step before left it.
    @State private var from: ListenerLook?
    /// When the headphones were found, in seconds into the step.
    @State private var connected: Double?
    /// The last touch: the screen goes dark a while after it.
    @State private var touched = Date.now
    @State private var isDark = false
    @State private var showsResult = false

    /// How long the listener stays ready after a pause.
    private static let readiness: TimeInterval = 15 * 60

    var body: some View {
        ZStack {
            background
            if showsResult {
                GroundingResultView(store: store, run: player.run ?? store.runs.last) { dismiss() }
                    .transition(.opacity)
            } else if let step {
                stage(step)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: showsResult)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear(perform: begin)
        .onDisappear(perform: end)
        .task(id: step) { await run() }
        .onChange(of: scenePhase) { _, phase in
            player.isActive = phase == .active
            // The room is only listened to in the open app.
            if phase == .background { Task { await room.stop() } }
            if phase == .active, step == .room { Task { await room.start() } }
        }
        .onChange(of: player.hasEnded) { _, ended in if ended { finish() } }
        .onChange(of: player.isPlaying) { _, _ in wake() }
    }

    private var background: some View {
        ZStack {
            Color(red: 0.03, green: 0.02, blue: 0.06)
            RadialGradient(colors: [Color(red: 0.14, green: 0.08, blue: 0.22), .clear], center: .center, startRadius: 0, endRadius: 420)
            Color.black.opacity(isDark ? 1 : 0)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: wake)
    }

    // MARK: The way through

    private func begin() {
        UIApplication.shared.isIdleTimerDisabled = true
        if chapter.sound == .noise {
            pulse.onBeat = { [player] in player.beat($0) }
            pulse.start(beta: store.isBeta == true)
        }
        // Back within a quarter of an hour: straight to the sound.
        go(ready.map { Date.now.timeIntervalSince($0) < Self.readiness } == true ? .listening : .headphones)
    }

    private func end() {
        UIApplication.shared.isIdleTimerDisabled = false
        pulse.stop()
        headphones.stop()
        player.stop()
        Task { await room.stop() }
    }

    private func go(_ next: ListenerStep) {
        if let step { from = look(step, at: .now) }
        since = .now
        connected = nil
        withAnimation(.easeInOut(duration: 0.4)) { step = next }
        wake()
    }

    private func skip() {
        guard let step, let next = ListenerStep(rawValue: step.rawValue + 1) else { return }
        go(next)
    }

    private func look(_ step: ListenerStep, at date: Date) -> ListenerLook {
        ListenerHologram.look(step, date.timeIntervalSince(since), from: from, connected: connected, still: reduceMotion)
    }

    /// Goes on when the step is done. Cancelled when the step changes.
    private func run() async {
        guard let step else { return }
        switch step {
        case .headphones:
            headphones.start()
            var settled = false
            while !Task.isCancelled {
                let time = Date.now.timeIntervalSince(since)
                if headphones.isConnected != (connected != nil) { connected = headphones.isConnected ? time : nil }
                if let connected {
                    let on = ListenerMotion.settled(connected)
                    if time >= on, !settled {
                        settled = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    if time >= on + 1.5 { go(.eyes); return }
                } else {
                    settled = false
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        case .eyes:
            // The question about the microphone comes now, not once the eyes are closed.
            if AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
                guard !Task.isCancelled else { return }
                from = nil
                since = .now
            }
            try? await Task.sleep(for: .seconds(ListenerMotion.blink.upperBound))
            guard !Task.isCancelled else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            go(.room)
        case .room:
            await room.start()
            while !Task.isCancelled {
                if room.meter.isQuiet {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    try? await Task.sleep(for: .seconds(0.7))
                    if !Task.isCancelled { go(.listening) }
                    return
                }
                // Without the microphone, or one that gives nothing, the listener judges the room.
                let isSilent = room.state == .measuring && room.meter.measured == 0 && Date.now.timeIntervalSince(since) > 6
                if room.state == .unavailable || isSilent {
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { go(.listening) }
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        case .listening:
            await room.stop()
            guard !Task.isCancelled else { return }
            ready = .now
            player.play(chapter)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if player.isPlaying { ready = .now }
                let dark = player.isPlaying && player.hold == nil && Date.now.timeIntervalSince(touched) > 6
                if dark != isDark { withAnimation(.easeInOut(duration: dark ? 2.5 : 0.35)) { isDark = dark } }
            }
        }
    }

    private func wake() {
        touched = .now
        if isDark { withAnimation(.easeInOut(duration: 0.35)) { isDark = false } }
    }

    private func finish() {
        isDark = false
        if let run = player.run, chapter.sound == .noise, run.isLongEnough {
            showsResult = true
            Task { await store.judge(with: health) }
        } else {
            dismiss()
        }
    }

    // MARK: The stage

    private func stage(_ step: ListenerStep) -> some View {
        VStack(spacing: 0) {
            top(step)
                .opacity(isDark ? 0 : 1)
            Spacer(minLength: 0)
            ListenerHologram(step: step, since: since, from: from, connected: connected, ring: ring(step),
                             still: reduceMotion, paused: isDark)
                .frame(maxWidth: .infinity)
                .frame(height: 470)
                .opacity(isDark ? 0.13 : 1)
                .contentShape(Rectangle())
                .onTapGesture { if step == .listening { wake() } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title(step))
            words(step)
                .frame(height: 86, alignment: .top)
                .opacity(isDark ? 0 : 1)
            Spacer(minLength: 0)
            controls(step)
                .frame(height: 84)
                .padding(.bottom, 12)
                .opacity(isDark ? 0 : 1)
                .allowsHitTesting(!isDark)
        }
        .padding(.horizontal, 20)
    }

    private func ring(_ step: ListenerStep) -> ListenerRing? {
        switch step {
        case .headphones, .eyes: nil
        case .room: .room(room.levels, quiet: room.meter.progress)
        case .listening: .progress(min(player.position / chapter.duration, 1))
        }
    }

    private func top(_ step: ListenerStep) -> some View {
        ZStack {
            if step != .listening {
                HStack(spacing: 8) {
                    ForEach([ListenerStep.headphones, .eyes, .room], id: \.self) { dot in
                        Capsule()
                            .fill(.white.opacity(dot.rawValue <= step.rawValue ? 0.9 : 0.22))
                            .frame(width: dot == step ? 22 : 7, height: 7)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Steg \(step.rawValue + 1) av 3")
            }
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.09), in: Circle())
                }
                .accessibilityLabel("Stäng")
                Spacer()
                beat
            }
        }
        .padding(.top, 8)
    }

    // The pulse now, when a watch sends it.
    @ViewBuilder
    private var beat: some View {
        if let bpm = pulse.bpm {
            HStack(spacing: 6) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(red: 1, green: 0.40, blue: 0.52))
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion && !isDark)
                Text("\(Int(bpm))")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(.white.opacity(0.09), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Puls \(Int(bpm))")
        }
    }

    private func title(_ step: ListenerStep) -> String {
        switch step {
        case .headphones: "Ta på dig hörlurarna"
        case .eyes: "Dämpa ljuset och blunda"
        case .room: room.state == .unavailable ? "Sök upp en tyst plats" : "Gör det tyst omkring dig"
        case .listening: chapter.title
        }
    }

    private func words(_ step: ListenerStep) -> some View {
        VStack(spacing: 10) {
            Text(title(step))
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            status(step)
                .font(.subheadline.weight(.semibold))
        }
        .id(step)
        .transition(.opacity)
    }

    @ViewBuilder
    private func status(_ step: ListenerStep) -> some View {
        let calm = HologramPalette.color(ListenerRenderer.calm), loud = HologramPalette.color(ListenerRenderer.loud)
        switch step {
        case .headphones where connected != nil:
            Label("Anslutna", systemImage: "checkmark.circle.fill").foregroundStyle(calm)
        case .room where room.state == .measuring && room.meter.measured > 0.4:
            if room.meter.isUnderLimit {
                Label("Tillräckligt tyst", systemImage: "checkmark.circle.fill").foregroundStyle(calm)
            } else {
                Label("För mycket ljud", systemImage: "speaker.wave.3.fill").foregroundStyle(loud)
            }
        case .listening:
            if let hold = player.hold {
                Text(hold).foregroundStyle(loud).multilineTextAlignment(.center)
            } else {
                Text(GroundingPanel.clock((chapter.duration - player.position).rounded(.up)))
                    .foregroundStyle(.white.opacity(0.6))
                    .monospacedDigit()
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func controls(_ step: ListenerStep) -> some View {
        if step == .listening {
            HStack(spacing: 30) {
                if chapter.sound == .stoic {
                    round("gobackward.15", label: "15 sekunder bakåt", size: 54) { player.back(); wake() }
                }
                round(player.isPlaying ? "pause.fill" : "play.fill", label: player.isPlaying ? "Pausa" : "Spela", size: 76, filled: true) {
                    player.toggle(chapter)
                }
                if chapter.sound == .stoic { Color.clear.frame(width: 54, height: 54) }
            }
        } else {
            round(step == .room ? "play.fill" : "chevron.right", label: step == .room ? "Starta ljudet" : "Nästa steg", size: 64, action: skip)
        }
    }

    private func round(_ symbol: String, label: String, size: CGFloat, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(filled ? AnyShapeStyle(LinearGradient(colors: [GroundingPalette.light, GroundingPalette.main],
                                                                  startPoint: .top, endPoint: .bottom))
                            : AnyShapeStyle(.white.opacity(0.12)), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The head through the steps, moving by the clock.
struct ListenerHologram: View {
    let step: ListenerStep
    let since: Date
    let from: ListenerLook?
    let connected: Double?
    let ring: ListenerRing?
    let still: Bool
    /// Stands still while the screen is dark, so listening costs next to nothing.
    let paused: Bool

    /// The head `time` seconds into the step, on its way from how the step before left it.
    static func look(_ step: ListenerStep, _ time: Double, from: ListenerLook?, connected: Double?, still: Bool) -> ListenerLook {
        let look = ListenerMotion.look(step, time, connected: connected, still: still)
        guard let from, time < 0.9 else { return look }
        return ListenerLook.mix(from, look, ListenerMotion.smooth(time / 0.9))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { timeline in
            let time = max(timeline.date.timeIntervalSince(since), 0)
            let look = Self.look(step, time, from: from, connected: connected, still: still)
            let ring = ring, moves = !still
            Canvas(rendersAsynchronously: true) { context, size in
                ListenerRenderer.draw(context, size: size, look: look, ring: ring, time: moves ? time : nil)
            }
        }
    }
}

/// After white noise: the pulse from start to end, and what it says.
struct GroundingResultView: View {
    @ObservedObject var store: GroundingStore
    let run: GroundingRun?
    let done: () -> Void
    @State private var since = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let effect = run.flatMap { store.effects[$0.id] }
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            Canvas(rendersAsynchronously: true) { context, size in
                var look = ListenerMotion.look(.listening, 0, connected: nil, still: true)
                look.nerve = effect?.verdict == .lowered ? 1 : 0.35
                ListenerRenderer.draw(context, size: size, look: look, ring: .progress(1), time: nil)
            }
            .frame(height: 300)
            .accessibilityHidden(true)

            if let run, let effect {
                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(effect.glow)
                        Text(effect.signed)
                            .font(.system(size: 64, weight: .semibold, design: .rounded))
                            .foregroundStyle(effect.glow)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(effect.signed) slag per minut")
                    Text(effect.title)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(effect.hypothesis)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                GroundingPulseCurve(run: run, samples: run.readings(store.healthPulse[run.id] ?? []), effect: effect,
                                    from: GroundingPalette.light, to: effect.glow, ink: .white)
                    .frame(height: 120)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "applewatch.radiowaves.left.and.right")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Väntar på pulsen")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Svaret visas på Grounding när klockan har synkat.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
            }
            Spacer(minLength: 0)
            Button(action: done) {
                Text("Klar")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
    }
}
