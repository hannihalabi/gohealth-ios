import Foundation

// Run from the repository root, with hannihalabi/gohealth-backend checked out next to it:
//   swiftc -parse-as-library GoHealth/BackendContract.swift GoHealth/ClinicalSyncOutbox.swift GoHealth/Nutrition.swift \
//     GoHealth/NutritionSamples.swift GoHealth/HealthAnalysis.swift Tests/BackendContractTests.swift -o /tmp/backend-contract-tests
//   /tmp/backend-contract-tests ../gohealth-backend
//
// The backend's contract fixtures are real responses of the database functions, made from synthetic data and
// checked against the database on every backend test run. Here the app decodes them with its own types, and the
// sync request the app encodes must have exactly the shape of the backend's request example.
@main
enum BackendContractTests {
    static func main() throws {
        precondition(CommandLine.arguments.count == 2, "Pass the gohealth-backend checkout")
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("contracts/fixtures")
        func data(_ name: String) throws -> Data { try Data(contentsOf: fixtures.appendingPathComponent(name + ".json")) }
        let decoder = JSONDecoder()

        // gohealth_patient_data
        let envelope = try decoder.decode(ClinicalEnvelope.self, from: data("gohealth_patient_data"))
        precondition(Set(envelope.records.map(\.kind)) == ["lab", "vaccination", "imaging"], "every record kind decodes")
        precondition(envelope.records.allSatisfy { $0.payload.date != nil && $0.published_at != nil }, "record times parse")
        let lab = envelope.records.first { $0.kind == "lab" }
        precondition(lab?.payload.observations?.count == 2, "lab observations decode")
        precondition(lab?.payload.observations?.contains { $0.numericValue != nil && $0.referenceLow != nil } == true,
                     "numeric results with a reference range decode")
        precondition(lab?.payload.observations?.contains { $0.referenceLow == nil && !$0.referenceText.isEmpty } == true,
                     "results with a text reference decode")
        let vaccination = envelope.records.first { $0.kind == "vaccination" }
        precondition(vaccination?.payload.vaccine != nil && vaccination?.payload.batch != nil, "vaccination fields decode")
        let imaging = envelope.records.first { $0.kind == "imaging" }
        precondition(imaging?.payload.modality == "CT" && imaging?.payload.conclusion != nil, "imaging report decodes")
        precondition(imaging?.imageArchive.map { $0.size >= 22 && $0.imageCount > 0 } == true, "image archive decodes")

        // The conversation and booking
        let opened = try decoder.decode(CareInbox.self, from: data("gohealth_messages"))
        precondition(opened.canReply && opened.messages.contains { $0.fromCareTeam && $0.booking?.isOpen == true },
                     "a booking request from the care team decodes")
        let slots = try decoder.decode(CareSlots.self, from: data("gohealth_booking_slots"))
        precondition(!slots.slots.isEmpty && slots.slots.allSatisfy { $0.endsAt > $0.startsAt }, "free times decode")
        let booked = try decoder.decode(CareInbox.self, from: data("gohealth_book_time"))
        precondition(booked.upcoming.count == 1 && booked.upcoming[0].isBooked && booked.upcoming[0].canUnbook
                     && booked.upcoming[0].startsAt != nil && booked.upcoming[0].clinicianName != nil, "a booked time decodes")
        precondition(booked.messages.contains { $0.isEvent }, "the booking appears as an event in the conversation")
        let sent = try decoder.decode(CareInbox.self, from: data("gohealth_send_message"))
        precondition(sent.messages.contains { !$0.fromCareTeam && $0.kind == "text" }, "the patient's reply decodes")
        let read = try decoder.decode(CareInbox.self, from: data("gohealth_mark_messages_read"))
        precondition(read.messages.filter(\.fromCareTeam).allSatisfy { $0.readAt != nil }, "read state decodes")
        let unbooked = try decoder.decode(CareInbox.self, from: data("gohealth_unbook_time"))
        precondition(unbooked.upcoming.isEmpty, "unbooking empties upcoming times")

        // analyze-health
        let analysis = try decoder.decode(HealthAnalysis.self, from: data("analyze-health"))
        precondition(analysis.isWrittenByAI && analysis.explanation == nil && analysis.criteria.count == analysis.of
                     && analysis.criteria.filter(\.met).count == analysis.met && analysis.advice != nil, "the health analysis decodes")
        precondition(analysis.points.allSatisfy { point in
            analysis.criteria.contains { $0.id == point.criterion && $0.met == point.met }
        }, "its points agree with the judgement")
        precondition(analysis.criteria.prefix(4).map(\.standing) == [.poor, .borderline, .good, .missed], "the levels decode")
        precondition(analysis.points.map(analysis.standing) == [.poor, .borderline, .missed, .missed, .good], "each sentence has its value's level")
        precondition(analysis.cost.map { $0 > 0 && $0 < 0.1 } == true, "the cost is counted per million tokens")
        // The app's list of made-up people is the server's.
        struct People: Decodable { struct Person: Decodable { let id, title: String }; let examples: [Person] }
        let people = try decoder.decode(People.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])
            .appendingPathComponent("supabase/functions/analyze-health/examples.json"))).examples
        precondition(people.map(\.id) == HealthAnalysisExample.all.map(\.id)
                     && people.map(\.title) == HealthAnalysisExample.all.map(\.title), "the same made-up people on both sides")
        let ready = try decoder.decode(HealthAnalysis.self, from: Data(#"{"example":"inga-varden","criteria_version":1,"source":"rules","reason":"key_rejected","met":0,"of":0,"criteria":[],"missing":["HRV"],"summary":"x","points":[],"connection":"","advice":null,"usage":null}"#.utf8))
        precondition(ready.explanation?.contains("API-nyckeln") == true && ready.cost == nil, "the ready-made text says why")

        // analyze-meal
        let meal = try MealAnalysis.decode(data("analyze-meal"))
        precondition(meal.isFood && meal.items.count == 2, "the meal analysis decodes with every nutrient and food group")
        let mealKeys = try JSONSerialization.jsonObject(with: data("analyze-meal")) as? [String: Any]
        for item in mealKeys?["items"] as? [[String: Any]] ?? [] {
            let sent = Set((item["nutrients"] as? [String: Any] ?? [:]).keys), known = Set(NutrientKind.allCases.map(\.rawValue))
            precondition(sent == known, "the app and analyze-meal have the same nutrients: \(sent.symmetricDifference(known).sorted())")
        }

        // leme-chat: the answer decodes, and the server's example request is one the app could have sent, with every value.
        let reply = try decoder.decode(LemeReply.self, from: data("leme-chat"))
        precondition(reply.text.contains("REM"), "Leme's answer decodes")
        struct Chat: Decodable { let messages: [LemeRequest.Line]; let values: [String: Int]; let history: LemeHistory; let food: LemeFood }
        let chat = try decoder.decode(Chat.self, from: data("leme-chat.request"))
        precondition(Set(chat.values.keys) == Set(LemeMeasure.allCases.map(\.rawValue)), "the app and leme-chat know the same values")
        let asked = LemeRequest(chat.messages.map { LemeMessage(role: $0.role, text: $0.text) },
                                shared: LemeShared(values: Dictionary(uniqueKeysWithValues: LemeMeasure.allCases.map { ($0, Double(chat.values[$0.rawValue] ?? -1)) }),
                                                   history: chat.history, food: chat.food))
        precondition(asked.messages == chat.messages && asked.values == chat.values, "the app sends the example unchanged")
        let sentChat = try JSONSerialization.jsonObject(with: JSONEncoder().encode(asked)) as? NSDictionary
        let example = try JSONSerialization.jsonObject(with: data("leme-chat.request")) as? NSDictionary
        precondition(sentChat != nil && sentChat == example, "in the same form")
        // The limits, read from the server's own list.
        let server = try String(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])
            .appendingPathComponent("supabase/functions/leme-chat/leme.ts"), encoding: .utf8)
        for measure in LemeMeasure.allCases {
            let limits = "min: \(Int(measure.range.lowerBound)), max: \(Int(measure.range.upperBound)),"
            precondition(server.replacingOccurrences(of: "_", with: "").contains("\(measure.rawValue.replacingOccurrences(of: "_", with: "")): { \(limits)"),
                         "the same limits for \(measure.rawValue)")
        }
        precondition(Set(chat.history.days[0].values.keys) == Set(LemeDaily.allCases.map(\.rawValue)), "the app and leme-chat know the same columns")
        for measure in LemeDaily.allCases {
            let limits = "min: \(Int(measure.range.lowerBound)), max: \(Int(measure.range.upperBound)),"
            precondition(server.replacingOccurrences(of: "_", with: "").contains("  \(measure.rawValue.replacingOccurrences(of: "_", with: "")): { \(limits) about"),
                         "the same limits for \(measure.rawValue) a day")
        }
        precondition(Set(chat.food.intake.keys) == Set(NutrientKind.allCases.map(\.rawValue) + ["produce_g"]), "the same nutrients")
        precondition(server.contains("days: \(LemeHistory.dayCount), months: \(LemeHistory.monthCount), meals: \(LemeFood.mealCount), title: \(LemeFood.titleLength)"),
                     "the same number of days, months and meals")

        // gohealth_sync_health_v3: what the app sends
        let heart = ClinicalPortalMetadata(title: "Puls", display_unit: "slag/min", healthkit_type: "HKQuantityTypeIdentifierHeartRate",
            source_bundle: "com.apple.health", source_version: "11.0", device_id: nil, user_entered: false, sample_class: "HKQuantitySample")
        var sleep = ClinicalPortalMetadata(title: "Registrerad sömn", display_unit: "", healthkit_type: "HKCategoryTypeIdentifierSleepAnalysis",
            source_bundle: "com.apple.health", source_version: "11.0", device_id: nil, user_entered: false, sample_class: "HKCategorySample")
        sleep.category_value = 3
        let steps = ClinicalPortalMetadata(title: "Steg per dag", display_unit: "steg", healthkit_type: "HKQuantityTypeIdentifierStepCount",
            source_bundle: "com.apple.HealthKit", source_version: nil, device_id: nil, user_entered: false,
            sample_class: "HKStatisticsCollection", observed_at: "2026-12-08T07:00:00.000Z")
        let batch = ClinicalVitalsBatch(
            p_samples: [
                ClinicalVitalSample(source_id: UUID(), kind: "heart-rate", value: 62, unit: "slag/min", start_at: "2026-12-07T08:00:00Z",
                    end_at: "2026-12-07T08:00:00Z", source: "Apple Watch · com.apple.health", definition: "heart-rate", metadata: heart),
                ClinicalVitalSample(source_id: UUID(), kind: "sleep", value: nil, unit: "interval", start_at: "2026-12-06T22:30:00Z",
                    end_at: "2026-12-07T05:45:00Z", source: "Apple Watch · com.apple.health", definition: "asleep-core", metadata: sleep),
                ClinicalVitalSample(source_id: UUID(), kind: "steps", value: 8412, unit: "count", start_at: "2026-12-06T23:00:00.000Z",
                    end_at: "2026-12-07T22:59:59.000Z", source: "Apple Hälsa", definition: "steps-daily", metadata: steps),
            ],
            p_deleted: [UUID()],
            p_display: [
                ClinicalDisplayValue(event_id: UUID(), key: "resting-heart-rate", display_kind: "current", title: "Vilopuls", section: "Hjärta",
                    value: "54", unit: "slag/min", source: "Apple Watch · idag 07:12", measured_at: nil, observed_at: "2026-12-08T07:00:00.000Z"),
                ClinicalDisplayValue(event_id: UUID(), key: "fev1-fvc", display_kind: "history", title: "FEV₁/FVC", section: "Lungfunktion",
                    value: "78", unit: "%", source: "Spirometer", measured_at: "2026-12-05T09:30:00.000Z",
                    observed_at: "2026-12-08T07:00:00.000Z", record_id: "spirometry-1"),
            ],
            p_state: "complete")
        let sent_ = paths(try JSONSerialization.jsonObject(with: JSONEncoder().encode(batch)))
        let expected = paths(try JSONSerialization.jsonObject(with: data("gohealth_sync_health_v3.request")))
        precondition(sent_ == expected, """
            The sync request differs from the backend example.
            Only the app sends: \(sent_.subtracting(expected).sorted())
            Only the backend example has: \(expected.subtracting(sent_).sorted())
            """)

        print("Backend contract tests passed: records, messages, booking, meal analysis and the sync request match gohealth-backend.")
    }

    /// Every path in a JSON value with its JSON type, e.g. "$.p_samples[].metadata.title: string".
    static func paths(_ value: Any, _ path: String = "$") -> Set<String> {
        switch value {
        case is NSNull: return ["\(path): null"]
        case let array as [Any]:
            return array.reduce(into: ["\(path): array"]) { $0.formUnion(paths($1, path + "[]")) }
        case let object as [String: Any]:
            return object.reduce(into: ["\(path): object"]) { $0.formUnion(paths($1.value, "\(path).\($1.key)")) }
        case let number as NSNumber:
            return ["\(path): \(CFGetTypeID(number) == CFBooleanGetTypeID() ? "boolean" : "number")"]
        case is String: return ["\(path): string"]
        default: return ["\(path): unknown"]
        }
    }
}
