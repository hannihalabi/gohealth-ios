import SwiftUI

/// The test period on the Mer page: how many days are left before the test version stops opening, and when.
struct TestPeriodCard: View {
    let period: TestPeriod
    let accent: Color

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let tint = period.isEndingSoon(now: context.date, calendar: calendar) ? Color.orange : accent
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Image(systemName: "hourglass")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(width: 44, height: 44)
                        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apples testperiod")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(period.headline(now: context.date, calendar: calendar))
                            .font(.headline)
                    }
                    Spacer(minLength: 0)
                }
                ProgressView(value: period.remaining(now: context.date))
                    .tint(tint)
                    .accessibilityHidden(true)
                Text(period.ending(now: context.date, calendar: calendar))
                    .font(.subheadline.weight(.semibold))
                Text("Apple godkänner en testversion i \(period.length) i taget. Sedan behöver appen installeras om. Dina uppgifter finns kvar.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .combine)
        }
    }
}

/// Every version of the app, newest first, with what changed in each.
struct VersionHistoryView: View {
    let background: Color

    var body: some View {
        let installed = AppVersions.installed()
        let current = AppVersions.release(build: installed.build)
        let earlier = AppVersions.releases.filter { $0 != current }
        List {
            Section("Installerad") {
                LabeledContent("Version", value: installed.version)
                LabeledContent("Bygg", value: installed.build.map(String.init) ?? "–")
                if let current { ReleaseRow(release: current) }
            }
            if !earlier.isEmpty {
                Section("Tidigare versioner") {
                    ForEach(earlier) { ReleaseRow(release: $0) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(background)
        .navigationTitle("Versioner")
    }
}

private struct ReleaseRow: View {
    let release: AppRelease

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(release.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text("Bygg \(release.build)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(AppVersions.dayName(release.date))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(release.changes, id: \.self) { change in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").accessibilityHidden(true)
                    Text(change)
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
