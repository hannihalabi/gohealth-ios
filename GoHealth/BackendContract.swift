import Foundation

// The app's side of the contract with gohealth-backend: the JSON the database functions send and receive.
// Foundation only, so Tests/BackendContractTests.swift can decode the backend's contract fixtures
// (gohealth-backend/contracts/fixtures) with exactly these types. Change these together with the backend.

// MARK: - gohealth_patient_data and gohealth_sync_health_v3
struct ClinicalEnvelope: Decodable { let records: [ClinicalRecord] }
struct ClinicalArchiveAttachment: Decodable, Identifiable {
    let id: UUID
    let size: Int
    let imageCount: Int
}
struct ClinicalRecord: Decodable, Identifiable {
    let id: UUID
    let kind: String
    let version: Int
    let payload: ClinicalPayload
    let published_at: String?
    let correction_reason: String?
    let imageArchive: ClinicalArchiveAttachment?

    enum CodingKeys: String, CodingKey {
        case id, kind, version, payload, published_at, correction_reason
        case imageArchive = "image_archive"
    }
}
struct ClinicalPayload: Decodable {
    let title: String
    let sampledAt: String
    let source: String
    let comment: String
    let observations: [ClinicalObservation]?
    let vaccine: String?
    let dose: String?
    let batch: String?
    let location: String?
    let modality: String?
    let bodyPart: String?
    let conclusion: String?

    var date: Date? { ClinicalDates.parse(sampledAt) }
}
enum ClinicalDates {
    static func parse(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}
struct ClinicalObservation: Decodable, Identifiable {
    let code: String
    let name: String
    let value: String
    let comparator: String
    let unit: String
    let referenceLow: Double?
    let referenceHigh: Double?
    let referenceText: String
    var id: String { code }
    var numericValue: Double? {
        guard comparator == "=", let number = Double(value), number.isFinite else { return nil }
        return number
    }
    var formattedValue: String { "\(comparator == "=" || comparator == "text" ? "" : comparator)\(value) \(unit)" }
    var reference: String {
        if !referenceText.isEmpty { return referenceText }
        if referenceLow == nil && referenceHigh == nil { return "Referensintervall saknas" }
        return "\(referenceLow.map { $0.formatted() } ?? "—") – \(referenceHigh.map { $0.formatted() } ?? "—") \(unit)"
    }
    var outsideReference: Bool {
        guard let number = numericValue else { return false }
        return referenceLow.map { number < $0 } == true || referenceHigh.map { number > $0 } == true
    }
}
struct ClinicalVitalSample: Encodable {
    let source_id: UUID
    let kind: String
    let value: Double?
    let unit: String
    let start_at: String
    let end_at: String
    let source: String
    let definition: String
    let metadata: ClinicalPortalMetadata
}
struct ClinicalPortalMetadata: Encodable {
    let title: String
    let display_unit: String
    let healthkit_type: String
    let source_bundle: String
    let source_version: String?
    let device_id: String?
    let user_entered: Bool
    let sample_class: String
    var observed_at: String? = nil
    var category_value: Int? = nil
    var workout_activity: UInt? = nil
}
struct ClinicalVitalsBatch: Encodable {
    var p_samples: [ClinicalVitalSample] = []
    var p_deleted: [UUID] = []
    var p_display: [ClinicalDisplayValue] = []
    var p_state: String = "syncing"
}

// MARK: - gohealth_messages, gohealth_send_message, gohealth_mark_messages_read and booking

/// Times from the server: UTC with or without fractional seconds.
fileprivate func careDate(_ text: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
}

/// "tis 25 nov 09:20–09:40" in Swedish time.
fileprivate func careTimeText(_ start: Date, _ end: Date?) -> String {
    let day = DateFormatter()
    day.locale = Locale(identifier: "sv_SE")
    day.timeZone = TimeZone(identifier: "Europe/Stockholm")
    day.dateFormat = "EEE d MMM HH:mm"
    let clock = DateFormatter()
    clock.locale = day.locale
    clock.timeZone = day.timeZone
    clock.dateFormat = "HH:mm"
    return day.string(from: start) + (end.map { "–" + clock.string(from: $0) } ?? "")
}

/// A request from the care team to book a time, and the time once booked.
struct CareBooking: Decodable, Identifiable, Equatable {
    let id: UUID
    let status: String
    let visitType: String
    let startsAt: Date?
    let endsAt: Date?
    let clinicianName: String?
    let canUnbook: Bool

    var isOpen: Bool { status == "open" }
    var isBooked: Bool { status == "booked" }
    var visitName: String {
        switch visitType {
        case "video": return "Videosamtal"
        case "phone": return "Telefonsamtal"
        default: return "Besök på mottagningen"
        }
    }
    var timeText: String? { startsAt.map { careTimeText($0, endsAt) } }

    enum CodingKeys: String, CodingKey {
        case id, status
        case visitType = "visit_type"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case clinicianName = "clinician_name"
        case canUnbook = "can_unbook"
    }

    init(id: UUID, status: String, visitType: String, startsAt: Date? = nil, endsAt: Date? = nil, clinicianName: String? = nil, canUnbook: Bool = false) {
        self.id = id
        self.status = status
        self.visitType = visitType
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.clinicianName = clinicianName
        self.canUnbook = canUnbook
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        status = try c.decode(String.self, forKey: .status)
        visitType = try c.decode(String.self, forKey: .visitType)
        startsAt = try c.decodeIfPresent(String.self, forKey: .startsAt).flatMap(careDate)
        endsAt = try c.decodeIfPresent(String.self, forKey: .endsAt).flatMap(careDate)
        clinicianName = try c.decodeIfPresent(String.self, forKey: .clinicianName)
        canUnbook = try c.decodeIfPresent(Bool.self, forKey: .canUnbook) ?? false
    }
}

/// One of the clinician's free times.
struct CareSlot: Decodable, Identifiable, Equatable {
    let id: UUID
    let startsAt: Date
    let endsAt: Date

    var timeText: String { careTimeText(startsAt, endsAt) }

    enum CodingKeys: String, CodingKey {
        case id
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }

    init(id: UUID, startsAt: Date, endsAt: Date) {
        self.id = id
        self.startsAt = startsAt
        self.endsAt = endsAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        guard let start = careDate(try c.decode(String.self, forKey: .startsAt)),
              let end = careDate(try c.decode(String.self, forKey: .endsAt)) else {
            throw DecodingError.dataCorruptedError(forKey: .startsAt, in: c, debugDescription: "Invalid date")
        }
        startsAt = start
        endsAt = end
    }

    static func examples(from now: Date = .now) -> [Self] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm") ?? .current
        let tomorrow = calendar.startOfDay(for: now.addingTimeInterval(86_400))
        let minutes = [9 * 60, 9 * 60 + 20, 9 * 60 + 40, 13 * 60]
        var slots: [Self] = []
        for day in 0..<3 {
            for minute in minutes {
                let start = tomorrow.addingTimeInterval(TimeInterval(day * 86_400 + minute * 60))
                slots.append(Self(id: UUID(), startsAt: start, endsAt: start.addingTimeInterval(20 * 60)))
            }
        }
        return slots
    }
}

struct CareSlots: Decodable {
    let slots: [CareSlot]
}

/// One message in the conversation between the patient and the care team.
struct CareMessage: Decodable, Identifiable, Equatable {
    let id: UUID
    let sender: String
    let kind: String
    let authorName: String
    let body: String
    let createdAt: Date
    let readAt: Date?
    let booking: CareBooking?

    var fromCareTeam: Bool { sender == "clinician" }
    /// A booking or cancellation, shown as a line in the conversation rather than a bubble.
    var isEvent: Bool { kind == "booked" || kind == "unbooked" }
    /// The clinician's name for messages from the care team, used in the notice.
    var clinicianName: String? { fromCareTeam ? authorName : nil }

    enum CodingKeys: String, CodingKey {
        case id, sender, kind, body, booking
        case authorName = "author_name"
        case createdAt = "created_at"
        case readAt = "read_at"
    }

    init(id: UUID, sender: String, kind: String = "text", authorName: String, body: String, createdAt: Date, readAt: Date?, booking: CareBooking? = nil) {
        self.id = id
        self.sender = sender
        self.kind = kind
        self.authorName = authorName
        self.body = body
        self.createdAt = createdAt
        self.readAt = readAt
        self.booking = booking
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sender = try c.decode(String.self, forKey: .sender)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "text"
        authorName = try c.decode(String.self, forKey: .authorName)
        body = try c.decode(String.self, forKey: .body)
        let created = try c.decode(String.self, forKey: .createdAt)
        guard let createdAt = careDate(created) else {
            throw DecodingError.dataCorruptedError(forKey: .createdAt, in: c, debugDescription: "Invalid date")
        }
        self.createdAt = createdAt
        readAt = try c.decodeIfPresent(String.self, forKey: .readAt).flatMap(careDate)
        booking = try c.decodeIfPresent(CareBooking.self, forKey: .booking)
    }

    func with(readAt: Date? = nil, booking: CareBooking? = nil) -> Self {
        Self(id: id, sender: sender, kind: kind, authorName: authorName, body: body, createdAt: createdAt,
             readAt: readAt ?? self.readAt, booking: booking ?? self.booking)
    }

    /// The test profile's message as written by the doctor the patient chose.
    func signed(by clinician: String) -> Self {
        guard fromCareTeam else { return self }
        let booking = booking.map {
            CareBooking(id: $0.id, status: $0.status, visitType: $0.visitType, startsAt: $0.startsAt, endsAt: $0.endsAt,
                        clinicianName: clinician, canUnbook: $0.canUnbook)
        }
        return Self(id: id, sender: sender, kind: kind, authorName: clinician, body: body, createdAt: createdAt,
                    readAt: readAt, booking: booking)
    }

    static let examples: [Self] = [
        Self(id: UUID(), sender: "clinician", kind: "booking", authorName: "Dr Sofia Lind",
             body: "Vi behöver ta om sköldkörtelprovet. Välj en tid för videosamtal nedan.",
             createdAt: .now.addingTimeInterval(-3_600), readAt: nil,
             booking: CareBooking(id: UUID(), status: "open", visitType: "video", clinicianName: "Dr Sofia Lind")),
        Self(id: UUID(), sender: "patient", authorName: "Du", body: "Tack, då bokar jag en tid.",
             createdAt: .now.addingTimeInterval(-86_400 * 2), readAt: nil),
        Self(id: UUID(), sender: "clinician", authorName: "Dr Sofia Lind", body: "Välkommen till GoHealth!",
             createdAt: .now.addingTimeInterval(-86_400 * 3), readAt: .now.addingTimeInterval(-86_400 * 3))
    ].sorted { $0.createdAt < $1.createdAt }
}

struct CareInbox: Decodable {
    let canReply: Bool
    let messages: [CareMessage]
    /// Booked times still ahead, also when the conversation has been closed.
    let upcoming: [CareBooking]

    enum CodingKeys: String, CodingKey {
        case canReply = "can_reply"
        case messages, upcoming
    }

    init(canReply: Bool, messages: [CareMessage], upcoming: [CareBooking] = []) {
        self.canReply = canReply
        self.messages = messages
        self.upcoming = upcoming
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        canReply = try c.decode(Bool.self, forKey: .canReply)
        messages = try c.decode([CareMessage].self, forKey: .messages)
        upcoming = try c.decodeIfPresent([CareBooking].self, forKey: .upcoming) ?? []
    }
}
