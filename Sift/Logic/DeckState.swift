import Foundation

/// The state machine behind the swipe deck: a fixed queue, a cursor, and an undo history.
/// It records nothing itself; the caller persists each verdict it returns.
nonisolated struct DeckState: Sendable {
    private(set) var queue: [String]
    private(set) var index = 0
    private(set) var history: [(id: String, verdict: Verdict)] = []

    /// - Parameters:
    ///   - assetIDs: The list in display order.
    ///   - decided: Assets that already have a verdict; they are skipped so the user resumes where they stopped.
    init(assetIDs: [String], decided: Set<String> = []) {
        queue = assetIDs.filter { !decided.contains($0) }
    }

    var current: String? { queue.indices.contains(index) ? queue[index] : nil }
    var next: String? { queue.indices.contains(index + 1) ? queue[index + 1] : nil }
    var isFinished: Bool { index >= queue.count }
    var canUndo: Bool { !history.isEmpty }
    var total: Int { queue.count }
    var completed: Int { min(index, queue.count) }
    var markedInSession: Int { history.count { $0.verdict == .marked } }
    var keptInSession: Int { history.count { $0.verdict == .keep } }

    /// Applies a verdict to the current card and advances. Returns the asset it was applied to.
    @discardableResult
    mutating func decide(_ verdict: Verdict) -> String? {
        guard let id = current else { return nil }
        history.append((id, verdict))
        index += 1
        return id
    }

    /// Steps back one card. Returns the asset whose verdict should be cleared.
    @discardableResult
    mutating func undo() -> String? {
        guard let last = history.popLast() else { return nil }
        index -= 1
        return last.id
    }

    /// Drops assets that no longer exist (deleted elsewhere) without disturbing the cursor.
    mutating func remove(missing existing: Set<String>) {
        let before = queue.prefix(index).count { !existing.contains($0) }
        queue.removeAll { !existing.contains($0) }
        history.removeAll { !existing.contains($0.id) }
        index = max(0, index - before)
    }
}
