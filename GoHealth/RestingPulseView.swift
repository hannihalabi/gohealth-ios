import SwiftUI

/// Nattpuls and Dagspuls: the latest of each against the person's own normal, both through the last thirty days, what
/// moves them, and every day's values.
struct RestingPulseView: View {
    @ObservedObject var health: HealthStore

    private let calendar = Calendar.current
    private static let days = 30
    private static let swedish = Locale(identifier: "sv_SE")

    var body: some View {
        let values = health.restingPulse()
        let today = calendar.startOfDay(for: .now)
        let log = BalanceLog.make(now: .now, lookback: Self.days, calendar: calendar, steps: [], energy: [], distance: [],
                                  workouts: [], nights: [], hrv: [], nightPulse: values.night,
                                  dayPulse: values.finishedDays(now: .now, calendar: calendar))
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if values.night.isEmpty && values.day.isEmpty {
                    ContentUnavailableView("Ingen vilopuls ännu", systemImage: "heart",
                                           description: Text("Bär klockan en natt och några timmar på dagen, så räknas båda värdena ut från din puls."))
                        .frame(minHeight: 320)
                } else {
                    panel(.night, values: values, log: log, today: today)
                    panel(.day, values: values, log: log, today: today)
                    explanation
                    dayList(log, values: values)
                }
                links
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(GoalStyle.page.ignoresSafeArea())
        .navigationTitle("Vilopuls")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await health.refresh() }
    }

    private func panel(_ kind: RestingPulse, values: RestingPulseDays, log: BalanceLog, today: Date) -> some View {
        let latest = values.latest(kind, now: .now, calendar: calendar)
        let normal = latest.flatMap { values.normal(kind, before: $0.day, calendar: calendar) }
        let key: KeyPath<BalanceDay, Double?> = kind == .night ? \.nightPulse : \.dayPulse
        let points = log.days.compactMap { day in
            day[keyPath: key].map { SignalChart.Point(date: day.date.addingTimeInterval(43_200), value: $0) }
        }
        let underWay = kind == .day && latest?.day == today
        let start = log.days.first?.date ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(BalancePalette.pulse(kind)).frame(width: 8, height: 8)
                Text(kind.title).font(.headline)
                Spacer()
                if let latest {
                    Text(calendar.isDate(latest.day, inSameDayAs: today) ? (kind == .night ? "I natt" : "Hittills idag")
                                                                         : (kind == .night ? "Natten till igår" : "Igår"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Text(latest.map { "\(Int($0.value.rounded()))" } ?? "–")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                Text("slag/min").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                if let normal, underWay {
                    Text("normalt \(Int(normal.rounded()))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let latest, let normal {
                    let change = Int(latest.value.rounded()) - Int(normal.rounded())
                    Text("\(change == 0 ? "som" : change > 0 ? "\(change) över" : "\(-change) under") ditt normala, \(Int(normal.rounded()))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            Text(underWay ? "\(kind.meaning) Dagens värde kan fortfarande sjunka." : kind.meaning)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if points.count >= 2 {
                SignalChart(points: points, usual: log.usualRange(key), color: BalancePalette.pulse(kind), higherIsBetter: false,
                            domain: start...end)
                HStack {
                    Text("Senaste \(Self.days) dagarna")
                    Spacer()
                    Text("Bandet är ditt normala")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .goalPanel()
        .accessibilityElement(children: .combine)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 12) {
            KostSectionLabel("Vad de säger")
            row("moon.fill", BalancePalette.pulse(.night), "Nattpulsen visar hur natten blev",
                "Sen mat, alkohol, stress, hård träning och infektioner höjer den ofta. En tupplur på dagen räknas inte.")
            row("sun.max.fill", BalancePalette.pulse(.day), "Dagspulsen visar hur du mår i vila",
                "Den följer mest konditionen och hur mycket dagen krävde. Kaffe och stress kan höja den.")
            Text("Ligger någon av dem tydligt högre än ditt normala flera dagar i rad och du mår dåligt, kontakta vården.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .goalPanel()
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func dayList(_ log: BalanceLog, values: RestingPulseDays) -> some View {
        let days = log.days.reversed().filter { $0.nightPulse != nil || values.day[$0.date] != nil }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                KostSectionLabel("Dag för dag")
                Spacer()
                Text(RestingPulse.night.title).frame(width: 74, alignment: .trailing)
                Text(RestingPulse.day.title).frame(width: 66, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .padding(.bottom, 6)
            ForEach(days) { day in
                HStack {
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Self.swedish)))
                    Spacer()
                    value(day.nightPulse).frame(width: 74, alignment: .trailing)
                    value(values.day[day.date]).frame(width: 66, alignment: .trailing)
                }
                .font(.subheadline)
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                if day.id != days.last?.id { Divider() }
            }
        }
        .goalPanel()
    }

    private func value(_ value: Double?) -> some View {
        Text(value.map { "\(Int($0.rounded()))" } ?? "–")
            .fontWeight(.semibold)
            .monospacedDigit()
            .foregroundStyle(value == nil ? .tertiary : .primary)
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 0) {
            link("Alla pulsmätningar", HeartRateHistoryView(health: health))
            Divider()
            link("Klockans egen vilopuls", HeartRateHistoryView(health: health, isResting: true))
        }
        .goalPanel()
    }

    private func link<Page: View>(_ title: String, _ page: Page) -> some View {
        NavigationLink {
            page
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .font(.subheadline)
            .foregroundStyle(GoalStyle.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
