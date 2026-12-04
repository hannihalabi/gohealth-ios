import Foundation

// Run from the repository root with swiftc GoHealth/AppVersions.swift Tests/AppVersionsTests.swift -o /tmp/app-versions-tests
@main
enum AppVersionsTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        func check(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); exit(1) }
        }

        // A provisioning profile is a signed envelope around a property list. Made up here: no real profile in the repo.
        let list = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CreationDate</key><date>2026-11-30T12:25:51Z</date>
        <key>ExpirationDate</key><date>2026-12-07T12:25:51Z</date>
        <key>Name</key><string>iOS Team Provisioning Profile: se.hemlakare.gohealth</string>
        </dict></plist>
        """
        let profile = Data([0x30, 0x82, 0x3c, 0x00, 0xff]) + Data(list.utf8) + Data([0xa0, 0x82, 0x3c, 0x3f])
        guard let period = TestPeriod.parse(profile: profile) else { check(false, "the dates are read from the profile"); return }
        check(period.expires == at(7, 13, 25).addingTimeInterval(51), "expires Monday 7 December 13:25:51 in Stockholm")
        check(period.length == "7 dagar", period.length)
        check(TestPeriod.parse(profile: Data("no profile".utf8)) == nil, "anything else is no test period")

        // Friday 4 December 13:51, when it was asked for: three days left, ending on Monday.
        let friday = at(4, 13, 51)
        check(period.daysLeft(now: friday, calendar: calendar) == 3, "\(period.daysLeft(now: friday, calendar: calendar))")
        check(period.headline(now: friday, calendar: calendar) == "3 dagar kvar", period.headline(now: friday, calendar: calendar))
        check(period.ending(now: friday, calendar: calendar) == "Slutar mån 7 dec kl. 13:25", period.ending(now: friday, calendar: calendar))
        check(!period.isEndingSoon(now: friday, calendar: calendar), "three days is not soon")
        check(abs(period.remaining(now: friday) - 2.98 / 7) < 0.01, "\(period.remaining(now: friday))")

        let sunday = at(6, 22)
        check(period.headline(now: sunday, calendar: calendar) == "1 dag kvar", period.headline(now: sunday, calendar: calendar))
        check(period.ending(now: sunday, calendar: calendar) == "Slutar i morgon kl. 13:25", period.ending(now: sunday, calendar: calendar))
        check(period.isEndingSoon(now: sunday, calendar: calendar), "the day before is soon")
        let monday = at(7, 9)
        check(period.headline(now: monday, calendar: calendar) == "Sista dagen", period.headline(now: monday, calendar: calendar))
        check(period.ending(now: monday, calendar: calendar) == "Slutar i dag kl. 13:25", period.ending(now: monday, calendar: calendar))
        let after = at(7, 14)
        check(period.headline(now: after, calendar: calendar) == "Testperioden har gått ut", period.headline(now: after, calendar: calendar))
        check(period.remaining(now: after) == 0, "nothing left after it ends")
        check(TestPeriod(created: at(1, 12), expires: at(1, 12).addingTimeInterval(365 * 86_400)).length == "ett år", "a paid account")

        // The version history: newest first, one entry per build, and the newest is the build the project makes.
        let builds = AppVersions.releases.map(\.build)
        check(builds == builds.sorted(by: >) && Set(builds).count == builds.count, "builds newest first, each once: \(builds)")
        let dates = AppVersions.releases.map(\.date)
        check(dates == dates.sorted(by: >), "dates newest first")
        check(AppVersions.releases.allSatisfy { !$0.title.isEmpty && !$0.changes.isEmpty }, "every version says what changed")
        check(AppVersions.dayName("2026-12-04", calendar: calendar) == "4 dec 2026", AppVersions.dayName("2026-12-04", calendar: calendar))
        let project = (try? String(contentsOfFile: "GoHealth.xcodeproj/project.pbxproj", encoding: .utf8)) ?? ""
        let projectBuilds = project.components(separatedBy: "CURRENT_PROJECT_VERSION = ").dropFirst().map { $0.prefix { $0.isNumber } }
        check(!projectBuilds.isEmpty && projectBuilds.allSatisfy { Int($0) == builds.first },
              "the project builds \(projectBuilds), the newest version in the history is \(builds.first ?? 0)")
        print("AppVersions: all checks passed")
    }
}
