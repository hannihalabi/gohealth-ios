import Foundation

/**
 The AI analysis of a week of lifestyle values, from the analyze-health Edge Function: code on the server judges the
 values against the list of criteria, Claude explains them, and the server checks the text. This is the test version,
 which only knows made-up people; no health data leaves the iPhone. Foundation only, so the tests can decode the
 backend's stored answer (gohealth-backend/contracts/fixtures/analyze-health.json) with these types.
 */
struct HealthAnalysis: Decodable, Equatable {
    struct Criterion: Decodable, Equatable, Identifiable {
        let id: String
        let title: String
        let area: String
        /// In words, as the server judged it: "5 t 58 min" against "minst 7 t".
        let value: String
        let goal: String
        let met: Bool
        /// "good", "borderline" or "poor"; nil for a goal that is not met and has no levels yet.
        let level: String?
        let days: Int
        /// The thirty days before and the difference, when there is enough to compare with.
        let before: String?
        let change: String?

        var standing: Standing {
            if met { return .good }
            return switch level {
            case "borderline": .borderline
            case "poor": .poor
            default: .missed
            }
        }
    }

    /// How a value stands against its goal.
    enum Standing: CaseIterable {
        case good, borderline, poor
        /// Not met, for a goal that has no levels yet.
        case missed

        var title: String {
            switch self {
            case .good: "Bra"
            case .borderline: "På gränsen"
            case .poor: "Behöver förbättras"
            case .missed: "Inte nått"
            }
        }
    }

    struct Point: Decodable, Equatable, Identifiable {
        let criterion: String
        let met: Bool
        let text: String
        var id: String { criterion }
    }
    struct Advice: Decodable, Equatable {
        let criterion: String
        let title: String
        let text: String
    }
    struct Usage: Decodable, Equatable {
        let input_tokens: Int
        let output_tokens: Int
    }

    let example: String
    let criteria_version: Int
    /// "ai" when Claude wrote the text and it passed the check, "rules" for the ready-made text.
    let source: String
    let reason: String?
    let met: Int
    let of: Int
    let criteria: [Criterion]
    let missing: [String]
    let summary: String
    let points: [Point]
    let connection: String
    let advice: Advice?
    let usage: Usage?

    /// How the value a sentence is about stands.
    func standing(of point: Point) -> Standing {
        criteria.first { $0.id == point.criterion }?.standing ?? (point.met ? .good : .missed)
    }

    var isWrittenByAI: Bool { source == "ai" }

    /// Why the ready-made text is shown, in plain words; nil when Claude's own text is.
    var explanation: String? {
        guard !isWrittenByAI else { return nil }
        switch reason {
        case "no_measurements": return "För få mätningar. AI:n tillfrågades inte."
        case "not_configured": return "API-nyckeln saknas i Supabase. Kontrollera att den heter ANTHROPIC_API_KEY."
        case "key_rejected": return "Claude godtog inte API-nyckeln. Skapa en ny i Claude Console och spara den i Supabase."
        case "busy": return "Claude är upptagen just nu. Försök igen om en stund."
        case "declined", "incomplete", "empty", "unreadable": return "Claude gav inget användbart svar (\(reason ?? ""))."
        case let reason? where reason.hasPrefix("api_error") || reason == "unexpected":
            return "Claude kunde inte nås (\(reason)). Kontrollera att kontot har krediter."
        default: return "Claudes text stoppades av kontrollen (\(reason ?? "okänt")). Därför visas den färdiga texten."
        }
    }

    /// The price of the answer in US dollars, from the list price of Claude Sonnet 5.5: 2 dollars per million tokens in
    /// and 10 out.
    var cost: Double? { usage.map { (Double($0.input_tokens) * 2 + Double($0.output_tokens) * 10) / 1_000_000 } }
}

/// A made-up person the server knows (examples.json in the backend).
struct HealthAnalysisExample: Identifiable, Hashable {
    let id: String
    let title: String
    let text: String

    static let all = [
        HealthAnalysisExample(id: "i-balans", title: "Allt i balans", text: "Når alla mål"),
        HealthAnalysisExample(id: "kort-somn", title: "Mycket träning, för lite sömn", text: "Rör sig mycket men sover kort"),
        HealthAnalysisExample(id: "stillasittande", title: "God sömn, lite rörelse", text: "Sover bra men går få steg"),
        HealthAnalysisExample(id: "utan-hrv", title: "Klocka utan HRV", text: "Saknar HRV och kost"),
        HealthAnalysisExample(id: "ny-anvandare", title: "Ny i appen", text: "Bara några dagars mätningar"),
        HealthAnalysisExample(id: "inga-varden", title: "Inga mätningar", text: "För lite för en analys")
    ]
}

enum HealthAnalysisError: LocalizedError, Equatable {
    case signedOut, quotaExceeded, offline, unavailable

    init(status: Int) {
        switch status {
        case 401: self = .signedOut
        case 429: self = .quotaExceeded
        default: self = .unavailable
        }
    }

    var errorDescription: String? {
        switch self {
        case .signedOut: "Logga in på ett konto för att fråga AI:n. Testprofilen har ingen anslutning till servern."
        case .quotaExceeded: "Dagens 40 analyser är slut. Måltidsbilderna räknas med. Försök igen senare."
        case .offline: "Ingen anslutning. Kontrollera internet och försök igen."
        case .unavailable: "Analysen är inte tillgänglig just nu. Försök igen om en stund."
        }
    }
}
