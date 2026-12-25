import Foundation

// What Leme sends: the end of the conversation, and the values only under the server's names and within its limits.
@main
enum LemeTests {
    static var failures = 0

    static func check(_ condition: Bool, _ message: String) {
        if !condition { failures += 1; print("FAIL: \(message)") }
    }

    static func main() throws {
        // The conversation: the latest lines, starting with a question and ending with the one to answer.
        let question = LemeMessage(role: .user, text: "Hur sover jag?")
        check(LemeRequest([question], shared: nil).messages == [.init(role: .user, text: "Hur sover jag?")], "one question")
        let long = (0..<41).map { LemeMessage(role: $0 % 2 == 0 ? .user : .assistant, text: "\($0)") }
        let sent = LemeRequest(long, shared: nil).messages
        check(sent.count <= LemeRequest.lines && sent.first?.role == .user && sent.last?.text == "40", "the end of a long conversation")
        check(zip(sent, sent.dropFirst()).allSatisfy { $0.role != $1.role }, "question and answer in turn")
        let retried = LemeRequest([question, LemeMessage(role: .user, text: "Och i natt?")], shared: nil).messages
        check(retried.map(\.text) == ["Och i natt?"], "a question without an answer is left out")
        let wordy = LemeRequest([LemeMessage(role: .user, text: String(repeating: "å", count: 1_500)),
                                 LemeMessage(role: .assistant, text: String(repeating: "ö", count: 5_000)), question], shared: nil)
        check(wordy.messages.map(\.text.count) == [1_000, 4_000, 14], "no line is longer than the server takes")

        // Nothing about the person goes along unless the values are shared.
        let quiet = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LemeRequest([question], shared: nil))) as? [String: Any]
        check(quiet.map { Set($0.keys) } == ["messages"], "without consent only the conversation is sent")
        let shared = LemeRequest([question], shared: LemeShared(values: [.sleepWeek: 431.6, .hrvWeek: 58, .nightPulseWeek: 9, .stepsToday: .nan, .age: 41]))
        check(shared.values == ["sleep_minutes_week": 432, "hrv_week": 58, "age": 41], "whole numbers, without impossible readings")

        // Every value has a title, a unit and limits.
        check(Set(LemeMeasure.allCases.map(\.title)).count == LemeMeasure.allCases.count, "each value has its own title")
        check(LemeMeasure.sleepWeek.format(431.6) == "7 t 12 min" && LemeMeasure.hrvWeek.format(57.6) == "58 ms", "values as they are read")
        check(LemeMeasure.allCases.allSatisfy { LemeMeasure.payload([$0: $0.range.lowerBound]).count == 1
            && LemeMeasure.payload([$0: $0.range.upperBound + 1]).isEmpty }, "the limits hold")

        check(LemeDaily.payload([.sleep: 402.4, .hrv: 0, .steps: .infinity, .nightPulse: 52]) == ["sleep_minutes": 402, "night_pulse": 52], "a day without impossible readings")

        // What an error says.
        check([401, 422, 429, 503, 504, 500, 501, 502, 404].map(LemeError.init(status:))
              == [.signedOut, .declined, .quotaExceeded, .busy, .busy, .unavailable, .unavailable, .unavailable, .unavailable], "statuses")
        check(LemeError(CancellationError()) == nil && LemeError(URLError(.cancelled)) == nil, "a stopped question is no error")
        check(LemeError(URLError(.notConnectedToInternet)) == .offline && LemeError(URLError(.timedOut)) == .busy
              && LemeError(URLError(.userAuthenticationRequired)) == .signedOut, "network errors")

        // The test profile's answers, with and without data.
        let month = { (name: String, sleep: Int) in LemeHistory.Month(month: name, days: 25, values: ["sleep_minutes": sleep, "steps": 8_605]) }
        let food = LemeFood(photoDays: 4, score: 71, intake: ["protein_g": 105, "fiber_g": 62, "produce_g": 53],
                            meals: [.init(time: "2026-12-25T12:30", title: "Lax", values: ["energy_kcal": 640])], nights: 3, nightsNeeded: 14, patterns: [])
        let all = LemeShared(values: [.sleepWeek: 431.6, .remWeek: 96, .highPulseToday: 4, .hrvWeek: 58, .hrvNormal: 55, .proteinWeek: 92],
                             history: LemeHistory(today: "2026-12-25", days: [], months: [month("2026-11", 415), month("2026-12", 431)]), food: food)
        func sample(_ text: String, _ shared: LemeShared?) -> String {
            LemeSamples.reply(to: LemeRequest([LemeMessage(role: .user, text: text)], shared: shared))
        }
        for text in ["Hur får jag mer REM-sömn?", "Ge mig ett pass för idag", "Hur äter jag?", "Hur återhämtad är jag?", "Hur har min månad varit?"] {
            for shared in [nil, all] {
                let reply = sample(text, shared)
                check(reply.count > 60 && !reply.contains("Optional"), "an example answer to \(text)")
            }
        }
        check(sample("Hur har min månad varit?", all).contains("7 t 11 min, förra månaden 6 t 55 min"), "a month beside the one before")
        check(sample("Hur äter jag?", all).contains("4 av de senaste 7") && sample("Hur äter jag?", all).contains("fiber 62 %"), "the food is judged")

        print(failures == 0 ? "Leme ok: \(LemeMeasure.allCases.count) values" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
