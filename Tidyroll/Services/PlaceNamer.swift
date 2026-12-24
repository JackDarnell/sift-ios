import CoreLocation
import Foundation
import MapKit
import Observation

/// Turns place coordinates into names with MapKit reverse geocoding, and caches the answers.
@Observable
final class PlaceNamer {
    private(set) var names: [String: String]

    @ObservationIgnored private var inFlight: Set<String> = []
    private static let defaultsKey = "placeNames"

    init() {
        names = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }

    func name(for place: Place) -> String {
        names[place.id] ?? PlaceClustering.coordinateLabel(latitude: place.latitude, longitude: place.longitude)
    }

    /// Resolves names one at a time (reverse geocoding is rate limited), biggest places first.
    func resolve(_ places: [Place], limit: Int = 40) async {
        for place in places.prefix(limit) where names[place.id] == nil && !inFlight.contains(place.id) {
            if Task.isCancelled { return }
            inFlight.insert(place.id)
            defer { inFlight.remove(place.id) }
            let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
            guard let request = MKReverseGeocodingRequest(location: location),
                  let item = try? await request.mapItems.first else { continue }
            let representations = item.addressRepresentations
            if let name = representations?.cityWithContext ?? representations?.cityName ?? item.name {
                names[place.id] = name
                UserDefaults.standard.set(names, forKey: Self.defaultsKey)
            }
        }
    }
}
