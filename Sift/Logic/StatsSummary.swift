import Foundation

/// Deletions in one calendar month, for the Stats chart.
nonisolated struct MonthlyDeletions: Identifiable, Hashable, Sendable {
    let month: Date
    var count: Int
    var bytes: Int64
    var id: Date { month }
}

nonisolated enum StatsSummary {

    /// Deletions bucketed by month for the last `months` months, oldest first, with empty months included.
    static func monthlyDeletions(_ entries: [DeletionEntry], months: Int = 6, today: Date = .now,
                                 calendar: Calendar = .current) -> [MonthlyDeletions] {
        guard let thisMonth = calendar.dateInterval(of: .month, for: today)?.start else { return [] }
        var buckets: [Date: MonthlyDeletions] = [:]
        for offset in 0..<months {
            if let start = calendar.date(byAdding: .month, value: -offset, to: thisMonth) {
                buckets[start] = MonthlyDeletions(month: start, count: 0, bytes: 0)
            }
        }
        for entry in entries {
            guard let start = calendar.dateInterval(of: .month, for: entry.date)?.start,
                  buckets[start] != nil else { continue }
            buckets[start]!.count += 1
            buckets[start]!.bytes += entry.bytes
        }
        return buckets.values.sorted { $0.month < $1.month }
    }

    /// Months in which every remaining item has a verdict.
    static func completedMonths(_ months: [MonthGroup], decided: Set<String>) -> Int {
        months.count { month in month.assetIDs.allSatisfy(decided.contains) }
    }
}
