import Foundation
import Observation
import SwiftData

/// One persisted swipe. Records for deleted assets are kept so stats survive the deletion.
@Model
final class DecisionRecord {
    @Attribute(.unique) var assetID: String
    var verdictRaw: Int
    var decidedAt: Date
    var isVideo: Bool
    /// File size, filled in when the asset is deleted.
    var bytes: Int64

    init(assetID: String, verdict: Verdict, decidedAt: Date = .now, isVideo: Bool, bytes: Int64 = 0) {
        self.assetID = assetID
        self.verdictRaw = verdict.rawValue
        self.decidedAt = decidedAt
        self.isVideo = isVideo
        self.bytes = bytes
    }
}

/// A confirmed deletion, as shown in Stats.
nonisolated struct DeletionEntry: Sendable, Hashable {
    let date: Date
    let bytes: Int64
    let isVideo: Bool
}

/// Source of truth for every swipe. Keeps an in-memory index for fast lookups and writes through to SwiftData.
@Observable
final class DecisionStore {
    private(set) var verdicts: [String: Verdict] = [:]
    private(set) var deletions: [DeletionEntry] = []
    /// `false` when the on-disk store could not be opened and swipes are only held in memory.
    private(set) var isPersistent = true

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var records: [String: DecisionRecord] = [:]

    init(inMemory: Bool = false) {
        func open(inMemory: Bool) throws -> ModelContext {
            let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
            return ModelContext(try ModelContainer(for: DecisionRecord.self, configurations: configuration))
        }
        var opened = true
        do {
            context = try open(inMemory: inMemory)
        } catch {
            // A damaged or unreadable store should not stop the app launching. Progress will not be
            // saved this session, but the user can still sort and delete.
            opened = false
            context = (try? open(inMemory: true)) ?? { fatalError("Could not create a decision store: \(error)") }()
        }
        isPersistent = opened
        for record in (try? context.fetch(FetchDescriptor<DecisionRecord>())) ?? [] {
            records[record.assetID] = record
            let verdict = Verdict(rawValue: record.verdictRaw) ?? .keep
            verdicts[record.assetID] = verdict
            if verdict == .deleted {
                deletions.append(DeletionEntry(date: record.decidedAt, bytes: record.bytes, isVideo: record.isVideo))
            }
        }
    }

    // MARK: Reading

    func verdict(for id: String) -> Verdict? { verdicts[id] }

    /// Assets that are still in the library and already have a verdict.
    var decidedIDs: Set<String> { Set(verdicts.lazy.filter { $0.value != .deleted }.map(\.key)) }
    var markedIDs: [String] { verdicts.lazy.filter { $0.value == .marked }.map(\.key) }
    var markedCount: Int { verdicts.values.count { $0 == .marked } }
    var keptCount: Int { verdicts.values.count { $0 == .keep } }
    var deletedCount: Int { deletions.count }
    var swipedCount: Int { verdicts.count }
    var bytesFreed: Int64 { deletions.reduce(0) { $0 + $1.bytes } }

    /// A photo recovered from Recently Deleted still has a `.deleted` record; it counts as unsorted again.
    func decidedCount(in ids: [String]) -> Int {
        ids.count { id in verdicts[id].map { $0 != .deleted } ?? false }
    }

    // MARK: Writing

    func set(_ verdict: Verdict, for asset: AssetItem) {
        if let record = records[asset.id] {
            record.verdictRaw = verdict.rawValue
            record.decidedAt = .now
        } else {
            let record = DecisionRecord(assetID: asset.id, verdict: verdict, isVideo: asset.isVideo)
            context.insert(record)
            records[asset.id] = record
        }
        verdicts[asset.id] = verdict
        save()
    }

    /// Forgets a verdict (undo, or "sort again").
    func clear(_ ids: some Sequence<String>) {
        for id in ids {
            guard let record = records[id], verdicts[id] != .deleted else { continue }
            context.delete(record)
            records[id] = nil
            verdicts[id] = nil
        }
        save()
    }

    /// Records that marked assets were removed from the library.
    func confirmDeleted(_ items: [AssetItem], sizes: [String: Int64], at date: Date = .now) {
        for item in items {
            // The record can already be gone if the library reloaded (and pruned) before we got here.
            let record = records[item.id] ?? {
                let created = DecisionRecord(assetID: item.id, verdict: .deleted, isVideo: item.isVideo)
                context.insert(created)
                records[item.id] = created
                return created
            }()
            record.verdictRaw = Verdict.deleted.rawValue
            record.decidedAt = date
            record.bytes = sizes[item.id] ?? 0
            verdicts[item.id] = .deleted
            deletions.append(DeletionEntry(date: date, bytes: record.bytes, isVideo: record.isVideo))
        }
        save()
    }

    /// Drops verdicts for assets that disappeared from the library some other way (deleted in Photos, for instance).
    func prune(existing: Set<String>) {
        // An empty library is far more likely to be Photos still loading (after a restore or an iOS
        // update) than the user deleting everything, and pruning then would erase all progress.
        guard !existing.isEmpty else { return }
        let gone = verdicts.filter { $0.value != .deleted && !existing.contains($0.key) }.map(\.key)
        if !gone.isEmpty { clear(gone) }
    }

    private func save() {
        try? context.save()
    }
}
