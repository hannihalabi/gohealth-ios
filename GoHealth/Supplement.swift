import Combine
import Foundation

// MARK: - DH4

/**
 DH4, the tablet GoHealth sells alongside the app. Intag asks every day whether the patient has taken it, and shows the
 vitamins and minerals with and without it.

 PRELIMINARY: the amounts below are placeholders, a typical multivitamin-mineral tablet for the nutrients the Nordic
 diet most often falls short in, until the product sheet is final. Replace them with the sheet's values per tablet and
 set `isPreliminary` to false; the app says the content is preliminary while it is true.
 */
struct SupplementProduct: Equatable {
    let name: String
    let dose: String
    let amounts: NutrientAmounts
    let isPreliminary: Bool

    static let dh4 = SupplementProduct(
        name: "DH4",
        dose: "1 tablett",
        amounts: NutrientAmounts([
            .vitaminA: 400, .vitaminD: 20, .vitaminE: 10, .vitaminK: 30, .vitaminC: 80,
            .thiamin: 1.1, .riboflavin: 1.4, .niacin: 16, .vitaminB6: 1.4, .folate: 200, .vitaminB12: 5,
            .calcium: 200, .magnesium: 100, .zinc: 7, .selenium: 50, .iodine: 100
        ]),
        isPreliminary: true
    )

    /// The nutrients the tablet has, in the wheel's order.
    var nutrients: [NutrientKind] { NutrientKind.essentials.filter { amounts[$0] > 0 } }
}

/// The tolerable upper intake levels from EFSA for adults, for the nutrients a tablet could take past them. For folate
/// and magnesium the level is for supplements only, so the tablet alone is checked against it.
struct UpperIntakeLevel: Equatable {
    let amount: Double
    let supplementOnly: Bool
}

extension NutrientKind {
    var upperLevel: UpperIntakeLevel? {
        switch self {
        case .vitaminD: .init(amount: 100, supplementOnly: false)
        case .vitaminE: .init(amount: 300, supplementOnly: false)
        case .vitaminB6: .init(amount: 12, supplementOnly: false)
        case .folate: .init(amount: 1000, supplementOnly: true)
        case .calcium: .init(amount: 2500, supplementOnly: false)
        case .magnesium: .init(amount: 250, supplementOnly: true)
        case .zinc: .init(amount: 25, supplementOnly: false)
        case .selenium: .init(amount: 255, supplementOnly: false)
        case .iodine: .init(amount: 600, supplementOnly: false)
        default: nil
        }
    }
}

extension SupplementProduct {
    /// The nutrients where the food and the tablet together pass the upper level.
    func overUpperLevel(food: NutrientAmounts) -> [NutrientKind] {
        NutrientKind.allCases.filter { kind in
            guard let level = kind.upperLevel, amounts[kind] > 0 else { return false }
            return (level.supplementOnly ? amounts[kind] : food[kind] + amounts[kind]) > level.amount
        }
    }
}

// MARK: - The daily question

/// The answer to "Har du tagit din DH4 idag?" for one day.
struct SupplementCheckIn: Codable, Equatable {
    /// yyyy-MM-dd in the patient's calendar.
    let day: String
    let taken: Bool
    let time: Date
}

/// The answers, kept beside the meals on this iPhone only. The test profile keeps example answers in memory and leaves
/// today unanswered, so the question shows.
@MainActor
final class SupplementStore: ObservableObject {
    @Published private(set) var checkIns: [String: SupplementCheckIn] = [:]

    let product: SupplementProduct
    let isBeta: Bool
    private let accountID: UUID
    private let calendar: Calendar
    private var isLoaded = false

    init(accountID: UUID, isBeta: Bool, product: SupplementProduct = .dh4, now: Date = .now, calendar: Calendar = .current) {
        self.accountID = accountID
        self.isBeta = isBeta
        self.product = product
        self.calendar = calendar
        if isBeta {
            // Taken on most mornings, missed on two days.
            for back in 1..<14 where back != 3 && back != 8 {
                guard let day = calendar.date(byAdding: .day, value: -back, to: now),
                      let time = calendar.date(bySettingHour: 7, minute: 40 + back % 4 * 5, second: 0, of: day) else { continue }
                let key = Self.key(day, calendar: calendar)
                checkIns[key] = SupplementCheckIn(day: key, taken: true, time: time)
            }
            isLoaded = true
        }
    }

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func answer(on day: Date) -> SupplementCheckIn? { checkIns[Self.key(day, calendar: calendar)] }

    func taken(on day: Date) -> Bool { answer(on: day)?.taken == true }

    /// The days among the last `count`, oldest first, and whether the tablet was taken.
    func lastDays(_ count: Int, now: Date) -> [(day: Date, taken: Bool?)] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            return (day, answer(on: day)?.taken)
        }
    }

    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = try? Data(contentsOf: fileURL()),
              let saved = try? Self.decoder.decode([SupplementCheckIn].self, from: data) else { return }
        checkIns = Dictionary(saved.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// Records today's answer; nil clears it, so the question shows again.
    func record(_ taken: Bool?, now: Date = .now) {
        let key = Self.key(now, calendar: calendar)
        checkIns[key] = taken.map { SupplementCheckIn(day: key, taken: $0, time: now) }
        guard !isBeta else { return }
        do {
            var folder = try fileURL().deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.complete])
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
            // A year is plenty to look back on.
            let kept = checkIns.values.sorted { $0.day > $1.day }.prefix(400)
            try Self.encoder.encode(Array(kept)).write(to: fileURL(), options: [.atomic, .completeFileProtection])
        } catch {
            // The answer stays for this session; the next answer tries again.
        }
    }

    private func fileURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Meals", isDirectory: true)
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
            .appendingPathComponent("supplements.json")
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
