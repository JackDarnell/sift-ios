import SwiftUI

@main
struct TidyrollApp: App {
    @State private var library = PhotoLibrary()
    @State private var store = DecisionStore()
    @State private var duplicates = DuplicateFinder()
    @State private var namer = PlaceNamer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(store)
                .environment(duplicates)
                .environment(namer)
        }
    }
}

struct RootView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if library.hasFullAccess {
                MainTabs()
            } else {
                PermissionView()
            }
        }
        .task { await library.start() }
        .onChange(of: scenePhase) { _, phase in
            // The user may have changed photo access in Settings while we were away.
            if phase == .active { Task { await library.start() } }
        }
        .onChange(of: library.assets) { _, assets in
            if library.hasLoaded { store.prune(existing: Set(assets.map(\.id))) }
        }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            Tab("Library", systemImage: "photo.on.rectangle.angled") {
                NavigationStack {
                    LibraryView()
                        .navigationDestination(for: SwipeList.self) { SwipeDeckView(list: $0) }
                }
            }
            Tab("Places", systemImage: "map") {
                PlacesView()
            }
            Tab("Stats", systemImage: "chart.bar.xaxis") {
                NavigationStack {
                    StatsView()
                }
            }
        }
    }
}
