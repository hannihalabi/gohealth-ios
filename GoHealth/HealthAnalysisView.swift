import SwiftUI

/// The test page for the AI analysis, under Mer: pick a made-up person and see what Claude answers, what the text was
/// checked against and what it cost.
struct HealthAnalysisTestView: View {
    /// Asks the server about one of its made-up people.
    let ask: (String) async throws -> HealthAnalysis

    var body: some View {
        List {
            Section {
                ForEach(HealthAnalysisExample.all) { example in
                    NavigationLink {
                        HealthAnalysisResultView(example: example, ask: ask)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(example.title).font(.headline)
                            Text(example.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } header: {
                Text("Påhittade personer")
            } footer: {
                Text("Test. Inga av dina egna värden skickas. Servern bedömer personens värden mot kriterierna, Claude förklarar och texten kontrolleras innan den visas här.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(GoalStyle.page)
        .navigationTitle("AI-analys")
    }
}

private struct HealthAnalysisResultView: View {
    let example: HealthAnalysisExample
    let ask: (String) async throws -> HealthAnalysis

    @State private var analysis: HealthAnalysis?
    @State private var failure: String?
    /// Raised by "Fråga igen", which runs the question anew.
    @State private var attempt = 0


    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let analysis {
                    answer(analysis)
                    criteria(analysis)
                    footer(analysis)
                } else if let failure {
                    card {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        again
                    }
                } else {
                    card {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Claude läser värdena…").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(GoalStyle.page)
        .navigationTitle(example.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) {
            // Coming back to the page does not ask, and pay, again.
            guard analysis == nil, failure == nil else { return }
            do {
                analysis = try await ask(example.id)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                failure = (error as? HealthAnalysisError ?? .unavailable).localizedDescription
            }
        }
    }

    private func answer(_ analysis: HealthAnalysis) -> some View {
        card {
            Label(analysis.isWrittenByAI ? "Skrivet av AI" : "Färdig text",
                  systemImage: analysis.isWrittenByAI ? "sparkles" : "text.alignleft")
                .font(.caption.weight(.semibold))
                .foregroundStyle(analysis.isWrittenByAI ? Color.purple : .secondary)
            Text(analysis.summary)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(analysis.points) { point in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle()
                        .fill(analysis.standing(of: point).tint)
                        .frame(width: 8, height: 8)
                        .accessibilityLabel(analysis.standing(of: point).title)
                    Text(point.text)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if !analysis.connection.isEmpty {
                Text(analysis.connection)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let advice = analysis.advice {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Råd · \(advice.title)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(advice.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if let explanation = analysis.explanation {
                Text(explanation)
                    .font(.footnote)
                    .foregroundStyle(HealthAnalysis.Standing.poor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What the server judged, which is what the text may speak of.
    private func criteria(_ analysis: HealthAnalysis) -> some View {
        card {
            Text(analysis.of == 0 ? "Bedömningen" : "Bedömningen · \(analysis.met) av \(analysis.of) mål")
                .font(.headline)
            ForEach(analysis.criteria) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.standing.symbol)
                        .foregroundStyle(item.standing.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(GoalStyle.ink)
                        Text(item.standing.title).fontWeight(.semibold).foregroundStyle(item.standing.ink)
                        Text("Mål: \(item.goal)")
                        if let change = item.change, let before = item.before {
                            Text("Tidigare \(before) · \(change)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(item.value).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            if !analysis.missing.isEmpty {
                Text("Inte mätt: \(analysis.missing.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func footer(_ analysis: HealthAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let usage = analysis.usage, let cost = analysis.cost {
                Text("Test: \(usage.input_tokens) tokens in, \(usage.output_tokens) ut · cirka \(cost.formatted(.number.precision(.fractionLength(3)).locale(Locale(identifier: "sv_SE")))) dollar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            again
        }
        .padding(.horizontal, 4)
    }

    private var again: some View {
        Button("Fråga igen", systemImage: "arrow.clockwise") {
            analysis = nil
            failure = nil
            attempt += 1
        }
        .font(.subheadline.weight(.semibold))
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .foregroundStyle(GoalStyle.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private extension HealthAnalysis.Standing {
    /// For dots and symbols.
    var tint: Color {
        switch self {
        case .good: Color(red: 0.09, green: 0.53, blue: 0.33)
        case .borderline: Color(red: 0.93, green: 0.70, blue: 0.10)
        case .poor, .missed: Color(red: 0.80, green: 0.38, blue: 0.05)
        }
    }

    /// For text: the yellow is darker, so that it can be read on white.
    var ink: Color {
        self == .borderline ? Color(red: 0.53, green: 0.38, blue: 0.00) : tint
    }

    /// Each has a shape of its own, so the colour is not alone in saying it.
    var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .borderline: "circle.lefthalf.filled"
        case .poor: "exclamationmark.circle.fill"
        case .missed: "circle"
        }
    }
}
