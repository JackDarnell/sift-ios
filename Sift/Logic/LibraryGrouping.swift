import Foundation

/// One calendar month of the library.
nonisolated struct MonthGroup: Identifiable, Hashable, Sendable {
    let year: Int
    let month: Int
    /// Newest first.
    var assetIDs: [String]

    var id: String { "month-\(year)-\(month)" }

    func title(calendar: Calendar = .current, locale: Locale = .current) -> String {
        var formatCalendar = calendar
        formatCalendar.locale = locale
        let symbols = formatCalendar.standaloneMonthSymbols
        return symbols.indices.contains(month - 1) ? symbols[month - 1].capitalized(with: locale) : "\(month)"
    }
}

/// On This Day photos for a single earlier year.
nonisolated struct YearGroup: Identifiable, Hashable, Sendable {
    let year: Int
    var assetIDs: [String]
    var id: Int { year }
}

/// Pure functions that slice the library into the lists shown on the Library screen.
nonisolated enum LibraryGrouping {

    /// Groups assets by calendar month, newest month first, newest asset first within a month.
    static func months(_ assets: [AssetItem], calendar: Calendar = .current) -> [MonthGroup] {
        var buckets: [Int: [AssetItem]] = [:]
        for asset in assets {
            let parts = calendar.dateComponents([.year, .month], from: asset.creationDate)
            guard let year = parts.year, let month = parts.month else { continue }
            buckets[year * 100 + month, default: []].append(asset)
        }
        return buckets.keys.sorted(by: >).map { key in
            let sorted = buckets[key]!.sorted { $0.creationDate > $1.creationDate }
            return MonthGroup(year: key / 100, month: key % 100, assetIDs: sorted.map(\.id))
        }
    }

    /// Assets taken on today's month and day in earlier years, most recent year first.
    /// On 28 February of a non-leap year, 29 February photos are included so they are never skipped.
    static func onThisDay(_ assets: [AssetItem], today: Date = .now, calendar: Calendar = .current) -> [YearGroup] {
        let now = calendar.dateComponents([.year, .month, .day], from: today)
        guard let thisYear = now.year, let month = now.month, let day = now.day else { return [] }

        var days: Set<Int> = [day]
        if month == 2, day == 28, !isLeapYear(thisYear) { days.insert(29) }

        var buckets: [Int: [AssetItem]] = [:]
        for asset in assets {
            let parts = calendar.dateComponents([.year, .month, .day], from: asset.creationDate)
            guard let year = parts.year, year < thisYear, parts.month == month,
                  let assetDay = parts.day, days.contains(assetDay) else { continue }
            buckets[year, default: []].append(asset)
        }
        return buckets.keys.sorted(by: >).map { year in
            YearGroup(year: year, assetIDs: buckets[year]!.sorted { $0.creationDate < $1.creationDate }.map(\.id))
        }
    }

    /// The last `days` days of photos. If that is a thin slice, falls back to the newest `minimum` assets.
    static func recents(_ assets: [AssetItem], today: Date = .now, days: Int = 30, minimum: Int = 50,
                        calendar: Calendar = .current) -> [String] {
        let sorted = assets.sorted { $0.creationDate > $1.creationDate }
        guard let cutoff = calendar.date(byAdding: .day, value: -days, to: today) else { return [] }
        let recent = sorted.prefix { $0.creationDate >= cutoff }
        if recent.count >= minimum { return recent.map(\.id) }
        return sorted.prefix(minimum).map(\.id)
    }

    /// A random handful of assets that have not been sorted yet.
    static func random<G: RandomNumberGenerator>(_ assets: [AssetItem], excluding decided: Set<String>,
                                                 count: Int = 30, using generator: inout G) -> [String] {
        let undecided = assets.lazy.filter { !decided.contains($0.id) }.map(\.id)
        return Array(Array(undecided).shuffled(using: &generator).prefix(count))
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }
}
