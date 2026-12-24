import Foundation

/// A cluster of photos taken near each other.
nonisolated struct Place: Identifiable, Hashable, Sendable {
    /// Grid cell key, stable for a given cell size.
    let id: String
    var latitude: Double
    var longitude: Double
    /// Newest first.
    var assetIDs: [String]

    var count: Int { assetIDs.count }
    var coverID: String? { assetIDs.first }
}

/// Pure grid clustering used by both the map (cell size follows the zoom level)
/// and the Places list (fixed, roughly city-sized cells).
nonisolated enum PlaceClustering {

    /// Roughly a city: 0.25 degrees of latitude is about 28 km.
    static let cityCellSize = 0.25

    /// Cell size that keeps pins from overlapping for a visible latitude span.
    static func cellSize(forLatitudeSpan span: Double) -> Double {
        min(max(span / 7, 0.002), 20)
    }

    /// Buckets located assets into square cells and returns one place per cell, biggest first.
    static func places(_ assets: [AssetItem], cellSize: Double) -> [Place] {
        struct Bucket { var latitudeSum = 0.0; var longitudeSum = 0.0; var assets: [AssetItem] = [] }
        var buckets: [String: Bucket] = [:]
        for asset in assets {
            guard let latitude = asset.latitude, let longitude = asset.longitude else { continue }
            let row = Int((latitude / cellSize).rounded(.down))
            let column = Int((longitude / cellSize).rounded(.down))
            let key = "\(cellSize):\(row):\(column)"
            buckets[key, default: Bucket()].latitudeSum += latitude
            buckets[key]!.longitudeSum += longitude
            buckets[key]!.assets.append(asset)
        }
        return buckets.map { key, bucket in
            let count = Double(bucket.assets.count)
            return Place(id: key,
                         latitude: bucket.latitudeSum / count,
                         longitude: bucket.longitudeSum / count,
                         assetIDs: bucket.assets.sorted { $0.creationDate > $1.creationDate }.map(\.id))
        }
        .sorted { ($0.count, $0.id) > ($1.count, $1.id) }
    }

    /// Merges places that resolved to the same name (a city split across two grid cells).
    static func merged(_ places: [Place], names: [String: String]) -> [(name: String?, place: Place)] {
        var named: [String: Place] = [:]
        var order: [String] = []
        var unnamed: [Place] = []
        for place in places {
            guard let name = names[place.id] else { unnamed.append(place); continue }
            if var existing = named[name] {
                let total = Double(existing.count + place.count)
                existing.latitude = (existing.latitude * Double(existing.count) + place.latitude * Double(place.count)) / total
                existing.longitude = (existing.longitude * Double(existing.count) + place.longitude * Double(place.count)) / total
                existing.assetIDs += place.assetIDs
                named[name] = existing
            } else {
                named[name] = place
                order.append(name)
            }
        }
        let result = order.map { (name: Optional($0), place: named[$0]!) } + unnamed.map { (name: nil, place: $0) }
        return result.sorted { $0.place.count > $1.place.count }
    }

    /// Human-readable stand-in until a place has been reverse geocoded.
    static func coordinateLabel(latitude: Double, longitude: Double) -> String {
        let ns = latitude >= 0 ? "N" : "S"
        let ew = longitude >= 0 ? "E" : "W"
        return String(format: "%.1f° %@, %.1f° %@", abs(latitude), ns, abs(longitude), ew)
    }
}
