import Foundation

/// What the duplicate finder knows about one photo.
nonisolated struct Fingerprint: Sendable, Hashable {
    let id: String
    let date: Date
    /// 64-bit difference hash of a small grayscale thumbnail.
    let hash: UInt64
    /// Width divided by height, used to stop a crop being treated as an exact copy.
    let aspect: Double
}

/// Pure grouping logic for the Duplicates feature.
///
/// Two rules create a pile:
/// 1. **Exact copies** anywhere in the library: same difference hash and same shape, confirmed by the
///    visual comparison (many unrelated flat images, such as blank or mostly white screenshots, share a hash).
/// 2. **Near-identical shots** taken close together: neighbours in time whose visual distance
///    (supplied by the caller, normally from Vision feature prints) is under a threshold.
nonisolated enum DuplicateClustering {

    /// How many following photos each photo is compared with.
    static let neighbourWindow = 6
    /// Photos further apart than this are never compared for near-duplicates.
    static let maxInterval: TimeInterval = 180
    /// Hamming distance at or below which two hashes count as near-identical when Vision is unavailable.
    static let hashFallbackThreshold = 6

    /// Pairs worth a (comparatively expensive) visual comparison: close neighbours in time.
    static func candidatePairs(_ prints: [Fingerprint]) -> [(Int, Int)] {
        let order = prints.indices.sorted { prints[$0].date < prints[$1].date }
        var pairs: [(Int, Int)] = []
        for (position, i) in order.enumerated() {
            for j in order.dropFirst(position + 1).prefix(neighbourWindow) {
                if prints[j].date.timeIntervalSince(prints[i].date) > maxInterval { break }
                pairs.append((i, j))
            }
        }
        return pairs
    }

    /// Groups fingerprints into piles of two or more.
    /// - Parameter isNearDuplicate: Decides whether a candidate pair shows the same scene.
    /// - Returns: Piles ordered newest first; inside a pile, oldest first.
    static func piles(_ prints: [Fingerprint], isNearDuplicate: (Fingerprint, Fingerprint) -> Bool) -> [[String]] {
        var sets = UnionFind(count: prints.count)

        // Rule 1: exact copies.
        var byHash: [UInt64: [Int]] = [:]
        for (index, print) in prints.enumerated() { byHash[print.hash, default: []].append(index) }
        for indices in byHash.values where indices.count > 1 {
            for other in indices.dropFirst() where abs(prints[other].aspect - prints[indices[0]].aspect) < 0.02 {
                if isNearDuplicate(prints[indices[0]], prints[other]) { sets.union(indices[0], other) }
            }
        }

        // Rule 2: near-identical neighbours.
        for (i, j) in candidatePairs(prints) where sets.find(i) != sets.find(j) {
            if isNearDuplicate(prints[i], prints[j]) { sets.union(i, j) }
        }

        var groups: [Int: [Int]] = [:]
        for index in prints.indices { groups[sets.find(index), default: []].append(index) }
        return groups.values
            .filter { $0.count > 1 }
            .map { $0.sorted { prints[$0].date < prints[$1].date } }
            .sorted { prints[$0.last!].date > prints[$1.last!].date }
            .map { $0.map { prints[$0].id } }
    }

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }

    /// Difference hash from a 9x8 grid of luminance values (row major, 72 bytes).
    /// Each bit records whether a pixel is brighter than its right-hand neighbour.
    static func differenceHash(luminance: [UInt8]) -> UInt64 {
        precondition(luminance.count == 72, "expected a 9x8 grayscale grid")
        var hash: UInt64 = 0
        for row in 0..<8 {
            for column in 0..<8 where luminance[row * 9 + column] > luminance[row * 9 + column + 1] {
                hash |= 1 << UInt64(row * 8 + column)
            }
        }
        return hash
    }
}

nonisolated struct UnionFind: Sendable {
    private var parent: [Int]

    init(count: Int) { parent = Array(0..<count) }

    mutating func find(_ x: Int) -> Int {
        var root = x
        while parent[root] != root { root = parent[root] }
        var node = x
        while parent[node] != root { (node, parent[node]) = (parent[node], root) }
        return root
    }

    mutating func union(_ a: Int, _ b: Int) {
        let (rootA, rootB) = (find(a), find(b))
        if rootA != rootB { parent[max(rootA, rootB)] = min(rootA, rootB) }
    }
}
