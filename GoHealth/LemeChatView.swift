import SwiftUI

/// The conversation with Leme. It lives in memory only: it is there until the app closes or a new chat begins.
@MainActor
final class LemeChat: ObservableObject {
    @Published private(set) var messages: [LemeMessage] = []
    @Published private(set) var isWaiting = false
    @Published private(set) var failure: LemeError?
    /// The answer being written out, and how much of it.
    @Published private(set) var writing: (id: UUID, shown: Int)?

    private let ask: (LemeRequest) async throws -> LemeReply
    private var task: Task<Void, Never>?

    init(ask: @escaping (LemeRequest) async throws -> LemeReply) { self.ask = ask }

    func send(_ text: String, shared: LemeShared?, writesOut: Bool) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isWaiting else { return }
        finishWriting()
        messages.append(LemeMessage(role: .user, text: String(question.prefix(LemeRequest.questionLength))))
        answer(shared: shared, writesOut: writesOut)
    }

    /// Asks the last question again after an error.
    func retry(shared: LemeShared?, writesOut: Bool) {
        guard failure != nil, messages.last?.role == .user, !isWaiting else { return }
        answer(shared: shared, writesOut: writesOut)
    }

    func stop() {
        task?.cancel()
        isWaiting = false
        finishWriting()
    }

    func startOver() {
        stop()
        messages = []
        failure = nil
    }

    func shownText(_ message: LemeMessage) -> String {
        guard let writing, writing.id == message.id else { return message.text }
        return String(message.text.prefix(writing.shown))
    }

    private func answer(shared: LemeShared?, writesOut: Bool) {
        failure = nil
        isWaiting = true
        let request = LemeRequest(messages, shared: shared)
        task = Task {
            do {
                let reply = try await ask(request)
                guard !Task.isCancelled else { return }
                let message = LemeMessage(role: .assistant, text: reply.text)
                if writesOut { writing = (message.id, 0) }
                messages.append(message)
                isWaiting = false
                // A few letters at a time, as fast as one reads.
                while let shown = writing?.shown, shown < message.text.count {
                    try await Task.sleep(for: .milliseconds(24))
                    writing?.shown = min(shown + 3, message.text.count)
                }
                writing = nil
            } catch {
                guard !Task.isCancelled else { return }
                isWaiting = false
                failure = LemeError(error)
            }
        }
    }

    private func finishWriting() { writing = nil }
}

/// What the person has agreed to send.
enum LemeSharing: String {
    case notAsked = "", questions
    /// Agreed before build 54, when only the values of the last seven days went along. It does not cover the history and
    /// the meals, so it is asked again.
    case weekOnly = "values"
    case everything

    var needsChoice: Bool { self == .notAsked || self == .weekOnly }
}

/**
 The Leme tab: Leme above and the conversation below, as in any chat. The first question asks what may be sent: the
 question alone, or the question with the person's own values, history and meals, which are listed. It can be changed at
 any time.
 */
struct LemeChatView: View {
    @ObservedObject var chat: LemeChat
    let firstName: String?
    var isBeta = false
    @Binding var sharing: LemeSharing
    /// Tells the tab bar to step aside for the keyboard.
    @Binding var writing: Bool
    /// Read when a question is sent, and for the list of what is shared.
    let data: () -> LemeShared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var draft = ""
    /// The question that waits for the choice of what may be sent.
    @State private var waiting: String?
    @State private var showsSharing = false
    @FocusState private var isWriting: Bool

    private let suggestions = ["Hur återhämtad är jag?", "Hur har min månad varit?", "Hur äter jag?",
                               "Hur får jag mer REM-sömn?", "Ge mig ett pass för idag"]

    private var mood: LemeAvatar.Mood { chat.isWaiting ? .thinking : chat.writing != nil ? .talking : .calm }
    private var isEmpty: Bool { chat.messages.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            conversation
            composer
        }
        .background(Color.white.ignoresSafeArea())
        .onChange(of: isWriting) { _, isWriting in writing = isWriting }
        .onDisappear { writing = false }
        .sheet(isPresented: $showsSharing, onDismiss: {
            // Closed without a choice: the question goes back to the field.
            if let question = waiting, sharing.needsChoice { draft = question }
            waiting = nil
        }) {
            LemeSharingView(data: data(), sharing: sharing, isBeta: isBeta) { choice in
                sharing = choice
                showsSharing = false
                if let question = waiting {
                    waiting = nil
                    send(question)
                }
            }
        }
    }

    // MARK: Leme

    private var header: some View {
        ZStack(alignment: .top) {
            HStack {
                Menu {
                    Button { showsSharing = true } label: { Label("Vad Leme får se", systemImage: "eye") }
                } label: {
                    icon("ellipsis")
                }
                .accessibilityLabel("Inställningar för Leme")
                Spacer()
                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { chat.startOver() }
                } label: {
                    icon("square.and.pencil")
                }
                .disabled(isEmpty)
                .opacity(isEmpty ? 0.35 : 1)
                .accessibilityLabel("Ny chatt")
            }
            .padding(.horizontal, 12)
            VStack(spacing: 6) {
                LemeAvatar(mood: mood, size: isWriting ? 84 : isEmpty ? 200 : 124)
                if !isWriting {
                    Text("Leme")
                        .font(isEmpty ? .title2.weight(.bold) : .headline)
                    if isEmpty {
                        Text("\(firstName.map { "Hej \($0)! " } ?? "")Fråga mig om träning, sömn, återhämtning och mat.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: isWriting)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: isEmpty)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(GoalStyle.ink)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    // MARK: The conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if isEmpty {
                        VStack(spacing: 8) {
                            ForEach(suggestions, id: \.self) { question in
                                Button { ask(question) } label: {
                                    Text(question)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(GoalStyle.ink)
                                        .frame(maxWidth: .infinity, minHeight: 46)
                                        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 10)
                    }
                    ForEach(chat.messages) { message in
                        bubble(message).id(message.id)
                    }
                    if chat.isWaiting { LemeThinkingDots().padding(.leading, 2) }
                    if let failure = chat.failure {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(failure.localizedDescription)
                                .font(.body)
                            if failure != .quotaExceeded && failure != .declined {
                                Button("Försök igen") { chat.retry(shared: shared, writesOut: writesOut) }
                                    .font(.subheadline.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .tint(GoalStyle.ink)
                            }
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { isWriting = false })
            .onChange(of: chat.messages.count) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: (chat.writing?.shown ?? 0) / 60) { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: isWriting) { _, writing in
                guard writing, !isEmpty else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
        }
    }

    @ViewBuilder
    private func bubble(_ message: LemeMessage) -> some View {
        switch message.role {
        case .user:
            Text(message.text)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.leading, 54)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("Du: \(message.text)")
        case .assistant:
            Text(chat.shownText(message))
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Leme: \(message.text)")
        }
    }

    // MARK: Writing

    private var composer: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Fråga Leme", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($isWriting)
                    .padding(.leading, 16)
                    .padding(.vertical, 12)
                    .onChange(of: draft) { _, text in
                        if text.count > LemeRequest.questionLength { draft = String(text.prefix(LemeRequest.questionLength)) }
                    }
                let isBusy = chat.isWaiting || chat.writing != nil
                let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    if isBusy { chat.stop() } else { ask(draft) }
                } label: {
                    Image(systemName: isBusy ? "stop.fill" : "arrow.up")
                        .font(.system(size: isBusy ? 13 : 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(isBusy || canSend ? GoalStyle.ink : Color.black.opacity(0.18), in: Circle())
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isBusy && !canSend)
                .accessibilityLabel(isBusy ? "Avbryt" : "Skicka")
            }
            .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(GoalStyle.hairline) }
            Text(isBeta ? "Testprofil: svaren är exempel och inget skickas." : "Leme är en AI och kan ha fel. Mår du dåligt, kontakta vården.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, isWriting ? 8 : 18)
        .frame(maxWidth: 640)
    }

    private var shared: LemeShared? { isBeta || sharing == .everything ? data() : nil }
    private var writesOut: Bool { !reduceMotion && !voiceOver }

    private func ask(_ question: String) {
        draft = ""
        // The keyboard goes, so that the answer and Leme have the room.
        isWriting = false
        if sharing.needsChoice && !isBeta {
            waiting = question
            showsSharing = true
        } else {
            send(question)
        }
    }

    private func send(_ question: String) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { chat.send(question, shared: shared, writesOut: writesOut) }
    }
}

/// Three dots that rise in turn while the answer is on its way.
private struct LemeThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3) { index in
                    Circle()
                        .fill(GoalStyle.ink.opacity(0.55))
                        .frame(width: 8, height: 8)
                        .offset(y: reduceMotion ? 0 : -3.5 * max(sin(time * 5 - Double(index) * 0.8), 0))
                }
            }
            .frame(height: 22)
        }
        .accessibilityElement()
        .accessibilityLabel("Leme tänker")
    }
}

// MARK: - What is sent

/// Asked before the first question leaves the phone, and open from the menu after that.
private struct LemeSharingView: View {
    let data: LemeShared
    let sharing: LemeSharing
    let isBeta: Bool
    let choose: (LemeSharing) -> Void

    @Environment(\.dismiss) private var dismiss

    /// What there is over time, with how much of it.
    private var history: [(title: String, amount: String)] {
        [("Dag för dag", data.history?.days.count ?? 0, "dag", "dagar"),
         ("Snitt per månad", data.history?.months.count ?? 0, "månad", "månader"),
         ("Fotade måltider, utan bilderna", data.food?.meals.count ?? 0, "måltid", "måltider")]
            .map { ($0.0, "\($0.1) \($0.1 == 1 ? $0.2 : $0.3)") }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Vad får Leme se?").font(.title2.weight(.bold))
                    if sharing == .weekOnly {
                        Text("Nytt: Leme kan se hela månader och det du äter. Därför frågar vi dig igen.")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text("Leme är en AI. Dina frågor skickas krypterat via GoHealths server till AI-tjänsten Claude från Anthropic i USA. GoHealth sparar inte samtalet. Anthropic kan spara det i upp till 30 dagar och får inte träna AI på det.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Vill du ha svar om just dig kan det här nedanför följa med varje fråga. Ditt namn, din e-post, dina bilder, provsvar och meddelanden från vården skickas aldrig.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    panel("Din historik", history, empty: "",
                          note: "Varje dag och månad har steg, träning, HPₘ, LPₘ, sömn, HRV, Nattpuls, Dagspuls och mat. Måltiderna följer med namn, tid och näring. Maten jämförs med rekommendationen för din ålder och ditt kön, och med dina nätter.")
                    panel("Dina värden just nu",
                          LemeMeasure.allCases.compactMap { measure in data.values[measure].map { (measure.title, measure.format($0)) } },
                          empty: "Inga mätvärden ännu.", note: nil)
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 4) {
                    Button { choose(.everything) } label: {
                        Text("Dela frågor och hälsodata")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Button { choose(.questions) } label: {
                        Text("Dela bara frågorna")
                            .font(.headline)
                            .foregroundStyle(GoalStyle.ink)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    if !isBeta {
                        Text(sharing.needsChoice ? "Du kan ändra dig när du vill, uppe till vänster."
                             : sharing == .everything ? "Nu delas frågor och hälsodata." : "Nu delas bara frågorna.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                if sharing != .notAsked {
                    ToolbarItem(placement: .destructiveAction) { Button("Sluta dela") { choose(.notAsked) } }
                }
            }
        }
    }

    private func panel(_ title: String, _ rows: [(title: String, amount: String)], empty: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelLabel(title).padding(.bottom, 8)
            if rows.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(rows, id: \.title) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.title).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(row.amount).fontWeight(.semibold).monospacedDigit()
                }
                .font(.footnote)
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                if row.title != rows.last?.title { Divider() }
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - The values

extension HealthStore {
    /// Everything that goes along with a question when the person has chosen to share it.
    func lemeData(age: Int?, meals: NutritionLog, reference: NutritionReference) -> LemeShared {
        let calendar = Calendar.current, now = Date.now, pulse = restingPulse()
        var measured: [LemeDaily: [Date: Double]] = [:]
        measured[.steps] = Dictionary(stepHistory.map { (calendar.startOfDay(for: $0.date), $0.count) }, uniquingKeysWith: max)
        measured[.training] = workouts.reduce(into: [:]) { days, workout in
            guard let start = workout.start, let minutes = workout.minutes else { return }
            days[calendar.startOfDay(for: start), default: 0] += minutes
        }
        measured[.highPulse] = pulseMinutesByDay(age: age)
        measured[.lowPulse] = calmHoursByDay().mapValues { $0 * 60 }
        let nights = sleepNights.filter { $0.asleep > 0 }
        func minutes(_ nights: [SleepNight], _ asleep: (SleepNight) -> TimeInterval) -> [Date: Double] {
            Dictionary(nights.map { ($0.wakeDay, asleep($0) / 60) }, uniquingKeysWith: max)
        }
        let staged = nights.filter { $0.duration(.rem) > 0 || $0.duration(.deep) > 0 }
        measured[.sleep] = minutes(nights, \.asleep)
        measured[.rem] = minutes(staged) { $0.duration(.rem) }
        measured[.deep] = minutes(staged) { $0.duration(.deep) }
        measured[.hrv] = DailyGoalPage.hrvDays(self)
        measured[.nightPulse] = pulse.night
        measured[.dayPulse] = pulse.day

        let after = MealNights.make(meals: meals.meals, nights: sleepNights, pulse: pulse.night, reference: reference, calendar: calendar)
        return LemeShared(
            values: lemeValues(age: age, meals: meals),
            history: LemeTimeline.history(measured, meals: meals, now: now, calendar: calendar),
            food: LemeTimeline.food(meals: meals, reference: reference, nights: after, now: now, calendar: calendar))
    }

    /// The values Leme may see: today and the last seven days, each against the person's own normal where there is one.
    /// Only what is measured is there.
    func lemeValues(age: Int?, meals: NutritionLog) -> [LemeMeasure: Double] {
        let calendar = Calendar.current, now = Date.now, today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        /// The last seven whole days; today is still going on.
        func week(_ days: [Date: Double]) -> Double? { mean(days.filter { $0.key >= start && $0.key < today }.map(\.value)) }

        var values: [LemeMeasure: Double] = [:]
        values[.age] = age.map(Double.init)
        let steps = Dictionary(stepHistory.map { (calendar.startOfDay(for: $0.date), $0.count) }, uniquingKeysWith: max)
        values[.stepsToday] = steps[today]
        values[.stepsWeek] = week(steps)
        if !workouts.isEmpty {
            values[.trainingWeek] = workouts.filter { ($0.start ?? .distantPast) >= start }.compactMap(\.minutes).reduce(0, +)
        }
        let high = pulseMinutesByDay(age: age)
        values[.highPulseToday] = high[today]
        values[.highPulseWeek] = week(high)
        values[.lowPulseWeek] = week(calmHoursByDay()).map { $0 * 60 }

        let nights = sleepNights.filter { $0.wakeDay > start && $0.asleep > 0 }
        values[.sleepLast] = nights.max { $0.wakeDay < $1.wakeDay }.flatMap { calendar.isDateInToday($0.wakeDay) ? $0.asleep / 60 : nil }
        values[.sleepWeek] = mean(nights.map { $0.asleep / 60 })
        let staged = nights.filter { $0.duration(.rem) > 0 || $0.duration(.deep) > 0 }
        values[.remWeek] = mean(staged.map { $0.duration(.rem) / 60 })
        values[.deepWeek] = mean(staged.map { $0.duration(.deep) / 60 })

        func body(_ measure: RecoveryMeasure, _ days: [Date: Double], _ latest: LemeMeasure, _ normal: LemeMeasure) {
            guard let value = RecoveryValues.body(measure, days, now: now, calendar: calendar) else { return }
            values[latest] = value.value
            values[normal] = value.normal
        }
        let pulse = restingPulse()
        body(.hrv, DailyGoalPage.hrvDays(self), .hrvWeek, .hrvNormal)
        body(.restingPulse, pulse.night, .nightPulseWeek, .nightPulseNormal)
        body(.restingPulse, pulse.day, .dayPulseWeek, .dayPulseNormal)
        values[.vo2max] = metricHistory["vo2-max"]?.max { $0.date < $1.date }?.numericValue

        if let day = meals.averageDay(in: meals.lastSevenDays(now: now)) {
            values[.energyWeek] = day[.energy]
            values[.proteinWeek] = day[.protein]
            values[.fiberWeek] = day[.fiber]
            values[.caffeineWeek] = day[.caffeine]
            values[.alcoholWeek] = day[.alcohol]
        }
        return values.filter { LemeMeasure.payload([$0.key: $0.value]).isEmpty == false }
    }
}
