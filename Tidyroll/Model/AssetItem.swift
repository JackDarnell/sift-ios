import Foundation

/// A lightweight, value-type snapshot of one photo or video in the library.
/// Everything the sorting logic needs, with no PhotoKit dependency, so it can be unit tested.
nonisolated struct AssetItem: Identifiable, Hashable, Sendable {
    let id: String
    var creationDate: Date
    var isVideo: Bool = false
    var isScreenshot: Bool = false
    var duration: TimeInterval = 0
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var latitude: Double?
    var longitude: Double?

    var hasLocation: Bool { latitude != nil && longitude != nil }
}

/// What the user decided about an asset.
nonisolated enum Verdict: Int, Sendable, Codable {
    /// Swiped right.
    case keep = 0
    /// Swiped left; waiting for confirmation on the review screen.
    case marked = 1
    /// Confirmed and removed from the library.
    case deleted = 2
}

/// A set of assets the user can open in the swipe deck.
nonisolated struct SwipeList: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var assetIDs: [String]

    static func == (lhs: SwipeList, rhs: SwipeList) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
