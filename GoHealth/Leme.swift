import Foundation

/**
 Leme, the chat about training, sleep, recovery and food. A question goes to the leme-chat Edge Function with the
 conversation so far, and with the person's own values when they have chosen to share them. Values go as numbers under
 fixed names, which the server knows and checks; a name, a lab result or anything from the care team is never among them.
 Foundation only, so the tests can check with swiftc that the app and the server know the same names.
 */
enum LemeMeasure: String, CaseIterable, Codable {
    case age
    case stepsToday = "steps_today"
    case stepsWeek = "steps_week"
    case trainingWeek = "training_minutes_week"
    case highPulseToday = "hpm_today"
    case highPulseWeek = "hpm_week"
    case lowPulseWeek = "lpm_week"
    case sleepLast = "sleep_minutes_last"
    case sleepWeek = "sleep_minutes_week"
    case remWeek = "rem_minutes_week"
    case deepWeek = "deep_minutes_week"
    case hrvWeek = "hrv_week"
    case hrvNormal = "hrv_normal"
    case nightPulseWeek = "night_pulse_week"
    case nightPulseNormal = "night_pulse_normal"
    case dayPulseWeek = "day_pulse_week"
    case dayPulseNormal = "day_pulse_normal"
    case vo2max
    case energyWeek = "energy_kcal_week"
    case proteinWeek = "protein_g_week"
    case fiberWeek = "fiber_g_week"
    case caffeineWeek = "caffeine_mg_week"
    case alcoholWeek = "alcohol_g_week"

    var title: String {
        switch self {
        case .age: "Ålder"
        case .stepsToday: "Steg idag"
        case .stepsWeek: "Steg per dag, senaste 7 dagarna"
        case .trainingWeek: "Träning, senaste 7 dagarna"
        case .highPulseToday: "HPₘ idag"
        case .highPulseWeek: "HPₘ per dag, senaste 7 dagarna"
        case .lowPulseWeek: "LPₘ per dag, senaste 7 dagarna"
        case .sleepLast: "Sömn senaste natten"
        case .sleepWeek: "Sömn per natt, senaste 7 nätterna"
        case .remWeek: "REM per natt"
        case .deepWeek: "Djupsömn per natt"
        case .hrvWeek: "HRV, senaste 7 dagarna"
        case .hrvNormal: "HRV, ditt normala"
        case .nightPulseWeek: "Nattpuls, senaste 7 nätterna"
        case .nightPulseNormal: "Nattpuls, ditt normala"
        case .dayPulseWeek: "Dagspuls, senaste 7 dagarna"
        case .dayPulseNormal: "Dagspuls, ditt normala"
        case .vo2max: "VO₂ max"
        case .energyWeek: "Energi per dag från fotograferad mat"
        case .proteinWeek: "Protein per dag"
        case .fiberWeek: "Fiber per dag"
        case .caffeineWeek: "Koffein per dag"
        case .alcoholWeek: "Alkohol per dag"
        }
    }

    /// The value as the person sees it before it is shared.
    func format(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return switch self {
        case .age: "\(whole) år"
        case .stepsToday, .stepsWeek: "\(whole)"
        case .trainingWeek, .highPulseToday, .highPulseWeek, .lowPulseWeek: "\(whole) min"
        case .sleepLast, .sleepWeek, .remWeek, .deepWeek: "\(whole / 60) t \(whole % 60) min"
        case .hrvWeek, .hrvNormal: "\(whole) ms"
        case .nightPulseWeek, .nightPulseNormal, .dayPulseWeek, .dayPulseNormal: "\(whole) slag/min"
        case .vo2max: "\(whole)"
        case .energyWeek: "\(whole) kcal"
        case .proteinWeek, .fiberWeek, .alcoholWeek: "\(whole) g"
        case .caffeineWeek: "\(whole) mg"
        }
    }

    /// What the server takes; the same limits as in leme-chat/leme.ts. A value outside them is a faulty reading and is
    /// left out rather than sent.
    var range: ClosedRange<Double> {
        switch self {
        case .age: 13...120
        case .stepsToday, .stepsWeek: 0...100_000
        case .trainingWeek: 0...6_000
        case .highPulseToday, .highPulseWeek, .lowPulseWeek: 0...1_440
        case .sleepLast, .sleepWeek, .remWeek, .deepWeek: 0...1_440
        case .hrvWeek, .hrvNormal: 1...400
        case .nightPulseWeek, .nightPulseNormal, .dayPulseWeek, .dayPulseNormal: 25...220
        case .vo2max: 5...100
        case .energyWeek: 0...15_000
        case .proteinWeek, .fiberWeek, .alcoholWeek: 0...1_000
        case .caffeineWeek: 0...5_000
        }
    }

    /// Whole numbers under the server's names, without what is not measured or cannot be right.
    static func payload(_ values: [LemeMeasure: Double]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: values.compactMap { measure, value in
            value.isFinite && measure.range.contains(value.rounded()) ? (measure.rawValue, Int(value.rounded())) : nil
        })
    }
}

struct LemeMessage: Identifiable, Equatable {
    enum Role: String, Codable { case user, assistant }

    let id = UUID()
    let role: Role
    let text: String
}

/// What is sent: the end of the conversation, and the values when they are shared.
struct LemeRequest: Encodable, Equatable {
    struct Line: Codable, Equatable {
        let role: LemeMessage.Role
        let text: String
    }

    /// The server's limits.
    static let lines = 16, questionLength = 1_000, answerLength = 4_000

    let messages: [Line]
    let values: [String: Int]?

    /// The latest lines, from a question on, ending with the question to answer. A question that never got an answer is
    /// left out when another one follows, so that the two take turns.
    init(_ conversation: [LemeMessage], values: [LemeMeasure: Double]?) {
        var turns: [LemeMessage] = []
        for message in conversation {
            if turns.last?.role == message.role { turns.removeLast() }
            turns.append(message)
        }
        let recent = turns.suffix(Self.lines).drop { $0.role != .user }
        messages = recent.map { Line(role: $0.role, text: String($0.text.prefix($0.role == .user ? Self.questionLength : Self.answerLength))) }
        self.values = values.map(LemeMeasure.payload)
    }
}

struct LemeReply: Decodable, Equatable {
    let text: String
}

enum LemeError: LocalizedError, Equatable {
    case signedOut, quotaExceeded, declined, busy, offline, unavailable

    init(status: Int) {
        switch status {
        case 401: self = .signedOut
        case 422: self = .declined
        case 429: self = .quotaExceeded
        case 503, 504: self = .busy
        default: self = .unavailable
        }
    }

    /// From whatever stopped the answer; nil when it was called off.
    init?(_ error: Error) {
        switch error {
        case let error as LemeError: self = error
        case is CancellationError: return nil
        case let error as URLError:
            switch error.code {
            case .cancelled: return nil
            case .userAuthenticationRequired: self = .signedOut
            case .timedOut: self = .busy
            default: self = .offline
            }
        default: self = .unavailable
        }
    }

    var errorDescription: String? {
        switch self {
        case .signedOut: "Din inloggning har gått ut. Logga ut och in igen i GoHealth."
        case .quotaExceeded: "Du har ställt dagens 60 frågor. Försök igen senare."
        case .declined: "Det kan jag inte svara på. Prova att fråga på ett annat sätt."
        case .busy: "Det är många som frågar just nu. Försök igen om en stund."
        case .offline: "Ingen anslutning. Kontrollera internet och försök igen."
        case .unavailable: "Jag kan inte svara just nu. Försök igen senare."
        }
    }
}

/// The test profile's answers. They are written in advance, and nothing is sent.
enum LemeSamples {
    static func reply(to request: LemeRequest) -> String {
        let text = request.messages.last?.text.lowercased() ?? ""
        func value(_ measure: LemeMeasure) -> String? { request.values?[measure.rawValue].map { measure.format(Double($0)) } }
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if has("sömn", "sov", "rem", "natt") {
            return "Du sover i snitt \(value(.sleepWeek) ?? "okänt länge") per natt, varav \(value(.remWeek) ?? "okänt mycket") REM. Mest REM kommer sent på natten.\n\nProva detta i kväll:\n• Gå och lägg dig 30 minuter tidigare.\n• Sista kaffet före kl. 14.\n• Svalt och mörkt i sovrummet."
        }
        if has("trän", "pass", "puls", "bdnf", "hpₘ", "hpm") {
            return "Du har \(value(.highPulseToday) ?? "0 min") HPₘ idag. Målet är 10 minuter, och då får du också BDNF-pilen att stiga.\n\nTa passet Puls hemma under Aktivitet. Det tar ungefär 11 minuter och kräver inga redskap."
        }
        if has("mat", "ät", "protein", "kost") {
            return "Du får i dig ungefär \(value(.proteinWeek) ?? "okänt mycket") protein om dagen från maten du har fotograferat.\n\nLägg gärna en större del av maten tidigare på dagen. Sen mat höjer ofta nattpulsen."
        }
        return "Din HRV är \(value(.hrvWeek) ?? "inte mätt") den senaste veckan, mot \(value(.hrvNormal) ?? "okänt") som är normalt för dig. Nattpulsen är \(value(.nightPulseWeek) ?? "inte mätt").\n\nEn bra dag för dig: tio minuter hög puls, dagsljus på förmiddagen och samma läggtid som igår."
    }
}
