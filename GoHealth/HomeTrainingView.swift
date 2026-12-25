import AudioToolbox
import SwiftUI

/**
 Träning hemma, under Fysisk aktivitet: sessions with one's own weight, dumbbells or a kettlebell. A session opens with
 its exercises, each shown by a figure that does it, and runs by itself once it is started: it counts the work and the
 rest, says what comes next and turns the page, so the phone can stand on the floor.
 */
struct HomeTrainingPanel: View {
    @AppStorage("homeTrainingGear") private var gear = TrainingGear.body

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelLabel("Träningspass")
            HStack(spacing: 6) {
                ForEach(TrainingGear.allCases, id: \.self) { choice in
                    let selected = choice == gear
                    Button { gear = choice } label: {
                        Text(choice.rawValue)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(selected ? .white : GoalStyle.ink)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(selected ? GoalStyle.ink : GoalStyle.page, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            VStack(spacing: 8) {
                ForEach(HomeSession.all.filter { $0.gear == gear }) { session in
                    NavigationLink { HomeSessionView(session: session) } label: { HomeSessionRow(session: session) }
                        .buttonStyle(.plain)
                }
            }
            NavigationLink { HomeExercisesView(gear: gear) } label: {
                HStack {
                    Text("Alla övningar")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(GoalStyle.ink)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .goalPanel()
    }
}

/// A session in the panel, with the figure in the middle of its first exercise.
private struct HomeSessionRow: View {
    let session: HomeSession

    var body: some View {
        HStack(spacing: 12) {
            TrainingFigure(exercise: session.cover, moves: false, isSmall: true)
                .frame(width: 104, height: 92)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.headline)
                    .foregroundStyle(GoalStyle.ink)
                Text(session.focus)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("\(session.minutes) min · \(Set(session.exercises).count) övningar")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(GoalStyle.ink, in: Circle())
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.title), \(session.gear.rawValue), \(session.focus), \(session.minutes) minuter")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - A session

struct HomeSessionView: View {
    let session: HomeSession

    @State private var isRunning = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.title2.weight(.bold))
                    Text("\(session.focus) · \(session.gear.need.lowercased())")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    tile("\(session.minutes) min", "totalt")
                    tile("\(session.rounds) varv", "\(session.exercises.count) övningar")
                    tile("\(session.work) s", "\(session.rest) s vila")
                }
                VStack(spacing: 0) {
                    ForEach(Array(session.exercises.enumerated()), id: \.offset) { index, exercise in
                        HomeExerciseRow(exercise: exercise)
                        if index < session.exercises.count - 1 { Divider() }
                    }
                }
                .goalPanel()
                Text("Bär du klockan räknas pulsen över 130 som HPₘ. Starta styrketräning på klockan samtidigt, så räknas passet också i Träning. Sluta om något gör ont.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle(session.gear.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { isRunning = true } label: {
                Label("Starta passet", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 640)
        }
        .fullScreenCover(isPresented: $isRunning) { HomeSessionPlayer(session: session) }
    }

    private func tile(_ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GoalStyle.hairline) }
        .accessibilityElement(children: .combine)
    }
}

/// An exercise with the figure doing it, what it trains and what to think of.
private struct HomeExerciseRow: View {
    let exercise: HomeExercise

    var body: some View {
        HStack(spacing: 12) {
            TrainingFigure(exercise: exercise, isSmall: true)
                .frame(width: 124, height: 118)
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.title).font(.headline)
                Text(exercise.muscles)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TrainingStyle.accent)
                Text(exercise.cue)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Every exercise for what one has at home.
struct HomeExercisesView: View {
    @State var gear: TrainingGear

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Picker("Redskap", selection: $gear) {
                    ForEach(TrainingGear.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                let exercises = HomeExercise.allCases.filter { $0.gear == gear }
                LazyVStack(spacing: 0) {
                    ForEach(exercises, id: \.self) { exercise in
                        HomeExerciseRow(exercise: exercise)
                        if exercise != exercises.last { Divider() }
                    }
                }
                .goalPanel()
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Övningar")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum TrainingStyle {
    /// The muscles that work, as on the figure.
    static let accent = HologramPalette.color(HologramPalette.accent)
    static let rest = FigureRenderer.gear
}

// MARK: - The session under way

/// The session in full screen. It starts at once and goes on by itself; the buttons are there for the one who wants to
/// pause or go past something.
struct HomeSessionPlayer: View {
    let session: HomeSession

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock: SessionClock
    @State private var now = Date.now

    init(session: HomeSession) {
        self.session = session
        _clock = State(initialValue: SessionClock(session.steps))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                progress
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(GoalStyle.ink)
                        .frame(width: 40, height: 40)
                        .background(GoalStyle.page, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Avsluta passet")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            if let step = clock.step { running(step) } else { finished }
        }
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.ignoresSafeArea())
        .task {
            clock.start(at: .now)
            while !Task.isCancelled {
                now = .now
                clock.advance(to: now)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: scenePhase) { _, phase in if phase == .background { clock.pause(at: .now) } }
        .sensoryFeedback(.impact(weight: .heavy), trigger: clock.index)
        .onChange(of: clock.index) {
            // Begin and end, as when a recording starts and stops. They follow the phone's silent switch.
            AudioServicesPlaySystemSound(clock.step?.kind == .work ? 1113 : 1114)
        }
        .onChange(of: secondsLeft) { _, left in
            if clock.isRunning, (1...3).contains(left) { AudioServicesPlaySystemSound(1057) }
        }
    }

    private var secondsLeft: Int { Int(clock.remaining(at: now).rounded(.up)) }

    /// One mark for each exercise of the session.
    private var progress: some View {
        HStack(spacing: 3) {
            ForEach(clock.steps.indices.filter { clock.steps[$0].kind == .work }, id: \.self) { index in
                let share = index < clock.index ? 1 : index == clock.index ? clock.share(at: now) : 0
                Capsule().fill(Color.black.opacity(0.10))
                    .overlay(alignment: .leading) {
                        GeometryReader { geometry in
                            Capsule().fill(TrainingStyle.accent).frame(width: geometry.size.width * share)
                        }
                    }
                    .frame(height: 4)
                    .clipShape(Capsule())
            }
        }
        .accessibilityHidden(true)
    }

    private func running(_ step: SessionStep) -> some View {
        let isWork = step.kind == .work
        return VStack(spacing: 0) {
            TrainingFigure(exercise: step.exercise)
                .id(step.exercise)
                .opacity(isWork ? 1 : 0.45)
                .frame(maxHeight: .infinity)
                .padding(.horizontal, 12)
            VStack(spacing: 6) {
                Text(isWork ? "Varv \(step.round) av \(session.rounds)" : step.kind == .ready ? "Gör dig redo" : "Vila. Nästa:")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isWork ? .secondary : TrainingStyle.rest)
                Text(step.exercise.title)
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                Text(step.exercise.cue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 44, alignment: .top)
            }
            .padding(.horizontal, 24)
            .accessibilityElement(children: .combine)
            Text("\(secondsLeft)")
                .font(.system(size: 104, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
                .foregroundStyle(isWork ? TrainingStyle.accent : TrainingStyle.rest)
                .accessibilityLabel("\(secondsLeft) sekunder kvar")
            HStack(spacing: 34) {
                control("backward.fill", "Föregående övning", 52) { clock.skip(-1, at: .now) }
                control(clock.isRunning ? "pause.fill" : "play.fill", clock.isRunning ? "Pausa" : "Fortsätt", 72) {
                    if clock.isRunning { clock.pause(at: .now) } else { clock.start(at: .now) }
                }
                control("forward.fill", "Nästa övning", 52) { clock.skip(1, at: .now) }
            }
            .padding(.bottom, 24)
        }
    }

    private func control(_ symbol: String, _ label: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        let isMain = size > 60
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(isMain ? .white : GoalStyle.ink)
                .frame(width: size, height: size)
                .background(isMain ? GoalStyle.ink : GoalStyle.page, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 112, height: 112)
                .background(TrainingStyle.accent, in: Circle())
                .accessibilityHidden(true)
            Text("Klart!").font(.largeTitle.weight(.bold))
            Text("Bar du klockan syns pulsen som HPₘ under Fysisk aktivitet.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button { dismiss() } label: {
                Text("Klar")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(24)
    }
}

private extension HomeSession {
    /// The exercise on the session's picture, so no two sessions of the same gear look alike.
    var cover: HomeExercise {
        switch id {
        case "vakna": .squat
        case "puls": .lunge
        case "mitten": .birdDog
        case "hantlar-hela": .gobletDumbbell
        case "hantlar-over": .shoulderPress
        case "kettlebell-sving": .swing
        default: exercises[1]
        }
    }
}
