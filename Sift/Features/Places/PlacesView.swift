import MapKit
import SwiftUI

/// The library on a world map, and as a list of places.
struct PlacesView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(PlaceNamer.self) private var namer

    private enum Mode: String, CaseIterable { case map = "Map", list = "List" }

    @State private var mode: Mode = .map
    @State private var position: MapCameraPosition = .automatic
    @State private var region: MKCoordinateRegion?
    @State private var path = NavigationPath()

    var body: some View {
        let located = library.assets.filter(\.hasLocation)

        NavigationStack(path: $path) {
            content(located)
                .navigationDestination(for: Place.self) { PlaceDetailView(place: $0) }
                .navigationDestination(for: SwipeList.self) { SwipeDeckView(list: $0) }
        }
    }

    private func content(_ located: [AssetItem]) -> some View {
        Group {
            if located.isEmpty {
                ContentUnavailableView("No Places Yet", systemImage: "mappin.slash",
                                       description: Text("Photos and videos saved with a location will appear on the map."))
            } else {
                switch mode {
                case .map: map(located)
                case .list: PlaceList(places: PlaceClustering.places(located, cellSize: PlaceClustering.cityCellSize))
                }
            }
        }
        .navigationTitle("Places")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }
        }
    }

    private func map(_ located: [AssetItem]) -> some View {
        let clusters = clusters(located)
        return Map(position: $position) {
            ForEach(clusters) { place in
                Annotation(namer.name(for: place),
                           coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)) {
                    Button { path.append(place) } label: { PlacePin(place: place) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(namer.name(for: place)), ^[\(place.count) item](inflect: true)")
                        .accessibilityHint("Shows the photos taken here")
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onAppear {
            // Open on the place with the most photos, zoomed out far enough to see its neighbours.
            guard region == nil, let top = PlaceClustering.places(located, cellSize: 5).first else { return }
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: top.latitude, longitude: top.longitude),
                span: MKCoordinateSpan(latitudeDelta: 60, longitudeDelta: 60)))
        }
        .onMapCameraChange(frequency: .onEnd) { region = $0.region }
    }

    /// Clusters follow the zoom level, and only what is on screen is drawn.
    private func clusters(_ located: [AssetItem]) -> [Place] {
        guard let region else {
            return Array(PlaceClustering.places(located, cellSize: PlaceClustering.cellSize(forLatitudeSpan: 120)).prefix(80))
        }
        let latitudeRange = (region.center.latitude - region.span.latitudeDelta)...(region.center.latitude + region.span.latitudeDelta)
        let halfLongitude = min(region.span.longitudeDelta, 180)
        let visible = located.filter { asset in
            guard let latitude = asset.latitude, let longitude = asset.longitude,
                  latitudeRange.contains(latitude) else { return false }
            var delta = abs(longitude - region.center.longitude)
            if delta > 180 { delta = 360 - delta }
            return delta <= halfLongitude
        }
        let size = PlaceClustering.cellSize(forLatitudeSpan: region.span.latitudeDelta)
        return Array(PlaceClustering.places(visible, cellSize: size).prefix(80))
    }
}

private struct PlacePin: View {
    let place: Place

    var body: some View {
        AssetThumbnail(id: place.coverID, side: 54, cornerRadius: 12)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 2.5) }
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            .overlay(alignment: .topTrailing) {
                Text(place.count, format: .number.notation(.compactName))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.tint, in: .capsule)
                    .offset(x: 8, y: -8)
            }
    }
}

private struct PlaceList: View {
    @Environment(PlaceNamer.self) private var namer
    let places: [Place]

    var body: some View {
        let rows = PlaceClustering.merged(places, names: namer.names)
        List(rows, id: \.place.id) { row in
            NavigationLink(value: row.place) {
                HStack(spacing: 12) {
                    AssetThumbnail(id: row.place.coverID, side: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name ?? namer.name(for: row.place)).font(.headline)
                        Text("^[\(row.place.count) item](inflect: true)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: places.map(\.id)) { await namer.resolve(places) }
    }
}

/// Photos from one place, with a button to start sorting them.
struct PlaceDetailView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(PlaceNamer.self) private var namer
    let place: Place

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 3)]

    var body: some View {
        let ids = place.assetIDs.filter { library.byID[$0] != nil }
        let remaining = ids.count - store.decidedCount(in: ids)

        ScrollView {
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(ids, id: \.self) { id in
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay { AssetImage(id: id, size: 130) }
                        .clipped()
                        .contentShape(.rect)
                        .overlay(alignment: .bottomTrailing) {
                            if let verdict = store.verdict(for: id) {
                                Image(systemName: verdict == .marked ? "trash.circle.fill" : "checkmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, verdict == .marked ? .red : .green)
                                    .padding(4)
                            }
                        }
                        .accessibilityHidden(true)
                }
            }
        }
        .navigationTitle(namer.name(for: place))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            NavigationLink(value: SwipeList(id: "place-\(place.id)", title: namer.name(for: place), assetIDs: ids)) {
                Text(remaining > 0 ? "Sort ^[\(remaining) Item](inflect: true)" : "Sorted")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.top, 10)
        }
        .task { await namer.resolve([place]) }
    }
}
