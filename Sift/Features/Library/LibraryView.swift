import SwiftUI

/// Home screen: every starting point for a cleanup.
struct LibraryView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(DuplicateFinder.self) private var duplicates

    @State private var showingReview = false
    @State private var randomList = SwipeList(id: "random", title: "Random", assetIDs: [])
    @State private var recentsList = SwipeList(id: "recents", title: "Recents", assetIDs: [])

    var body: some View {
        let months = library.months
        let onThisDay = library.onThisDay

        List {
            if !library.hasLoaded {
                Section { ProgressView("Loading your library…").frame(maxWidth: .infinity) }
            } else if library.assets.isEmpty {
                ContentUnavailableView("No Photos Yet", systemImage: "photo.on.rectangle",
                                       description: Text("Photos and videos you take will appear here, ready to sort."))
            } else {
                if !store.isPersistent {
                    Section {
                        Label("Sift could not open its saved progress. You can keep sorting, but swipes from this session will not be remembered.",
                              systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if !onThisDay.isEmpty {
                    Section { OnThisDayRow(groups: onThisDay) }
                }

                if store.markedCount > 0 {
                    Section {
                        Button { showingReview = true } label: {
                            LabeledContent {
                                Text(store.markedCount, format: .number)
                            } label: {
                                Label("Review Marked Items", systemImage: "trash")
                            }
                        }
                        .tint(.red)
                    } footer: {
                        Text("Nothing is deleted until you confirm.")
                    }
                }

                Section("Start With") {
                    listLink(title: "Recents", systemImage: "clock", tint: .blue, list: recentsList)
                    listLink(title: "Random", systemImage: "shuffle", tint: .purple, list: randomList)
                    NavigationLink {
                        DuplicatesView()
                    } label: {
                        LabeledContent {
                            let count = duplicates.currentPiles(existing: library.byID).count
                            if count > 0 { Text(count, format: .number) }
                        } label: {
                            Label("Duplicates", systemImage: "square.on.square").symbolIconTint(.orange)
                        }
                    }
                    if !library.albums.isEmpty {
                        NavigationLink {
                            AlbumsView()
                        } label: {
                            LabeledContent {
                                Text(library.albums.count, format: .number)
                            } label: {
                                Label("Albums", systemImage: "rectangle.stack").symbolIconTint(.teal)
                            }
                        }
                    }
                }

                ForEach(years(months), id: \.self) { year in
                    Section(String(year)) {
                        ForEach(months.filter { $0.year == year }) { month in
                            MonthRow(month: month)
                        }
                    }
                }
            }
        }
        .navigationTitle("Sift")
        .sheet(isPresented: $showingReview) { ReviewView() }
        .onAppear { refreshLists() }
        .onChange(of: library.assets) { refreshLists() }
    }

    /// Recents and Random are rebuilt when the screen appears or the library changes, not on every redraw.
    private func refreshLists() {
        recentsList.assetIDs = LibraryGrouping.recents(library.assets)
        var generator = SystemRandomNumberGenerator()
        let ids = LibraryGrouping.random(library.assets, excluding: store.decidedIDs, using: &generator)
        randomList = SwipeList(id: "random-\(UUID().uuidString)", title: "Random", assetIDs: ids)
    }

    private func years(_ months: [MonthGroup]) -> [Int] {
        var seen: [Int] = []
        for month in months where seen.last != month.year { seen.append(month.year) }
        return seen
    }

    private func listLink(title: String, systemImage: String, tint: Color, list: SwipeList) -> some View {
        NavigationLink(value: list) {
            LabeledContent {
                Text(list.assetIDs.count, format: .number)
            } label: {
                Label(title, systemImage: systemImage).symbolIconTint(tint)
            }
        }
        .disabled(list.assetIDs.isEmpty)
    }
}

private extension View {
    /// Tints only the icon of a `Label`, leaving the title in the primary colour.
    func symbolIconTint(_ color: Color) -> some View {
        labelStyle(TintedIconLabelStyle(color: color))
    }
}

private struct TintedIconLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.foregroundStyle(color)
        }
    }
}

/// One month, with progress and a crossed-out title once it is fully sorted.
struct MonthRow: View {
    @Environment(DecisionStore.self) private var store
    let month: MonthGroup

    var body: some View {
        let total = month.assetIDs.count
        let done = store.decidedCount(in: month.assetIDs)
        let finished = done >= total

        NavigationLink(value: SwipeList(id: month.id, title: "\(month.title()) \(String(month.year))",
                                        assetIDs: month.assetIDs)) {
            HStack(spacing: 12) {
                AssetThumbnail(id: month.assetIDs.first, side: 52)
                    .opacity(finished ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(month.title())
                        .font(.headline)
                        .strikethrough(finished)
                        .foregroundStyle(finished ? .secondary : .primary)
                    Text(done == 0 ? "^[\(total) item](inflect: true)" : "\(done) of \(total) sorted")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if finished {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel("Finished")
                } else if done > 0 {
                    Gauge(value: Double(done), in: 0...Double(total)) { EmptyView() }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .scaleEffect(0.5)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Featured card for photos taken on today's date in earlier years.
struct OnThisDayRow: View {
    let groups: [YearGroup]

    var body: some View {
        let ids = groups.flatMap(\.assetIDs)
        let title = Date.now.formatted(.dateTime.day().month(.wide))

        NavigationLink(value: SwipeList(id: "on-this-day-\(title)", title: "On This Day", assetIDs: ids)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(ids.prefix(3), id: \.self) { id in
                        Color.clear
                            .frame(height: 96)
                            .overlay { AssetImage(id: id, size: 140) }
                            .clipShape(.rect(cornerRadius: 12))
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Label("On This Day", systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(title).font(.title3.bold())
                    Text(summary(count: ids.count))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func summary(count: Int) -> String {
        let years = groups.map { String($0.year) }
        let list = years.count > 3 ? "\(years.count) earlier years" : years.formatted(.list(type: .and))
        return "\(count) \(count == 1 ? "memory" : "memories") from \(list)"
    }
}

/// Albums and smart albums.
struct AlbumsView: View {
    @Environment(PhotoLibrary.self) private var library
    @State private var opened: SwipeList?
    @State private var loadingID: String?

    var body: some View {
        List(library.albums) { album in
            Button {
                loadingID = album.id
                Task {
                    let ids = await library.assetIDs(inAlbum: album.id)
                    loadingID = nil
                    opened = SwipeList(id: "album-\(album.id)", title: album.title, assetIDs: ids)
                }
            } label: {
                LabeledContent {
                    if loadingID == album.id { ProgressView() } else { Text(album.count, format: .number) }
                } label: {
                    Label(album.title, systemImage: album.systemImage)
                }
            }
            .tint(.primary)
        }
        .navigationTitle("Albums")
        .navigationDestination(item: $opened) { SwipeDeckView(list: $0) }
    }
}
