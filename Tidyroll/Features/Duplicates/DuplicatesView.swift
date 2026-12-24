import SwiftUI

/// Piles of identical and near-identical photos.
struct DuplicatesView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(DuplicateFinder.self) private var finder

    var body: some View {
        let piles = finder.currentPiles(existing: library.byID)
        let open = piles.filter { store.decidedCount(in: $0) < $0.count }
        let sorted = piles.count - open.count

        Group {
            if finder.isScanning {
                VStack(spacing: 16) {
                    ProgressView(value: finder.progress) {
                        Text("Looking for lookalikes…")
                    } currentValueLabel: {
                        Text(finder.progress, format: .percent.precision(.fractionLength(0)))
                    }
                    Text("This happens on your device. You can leave this screen and come back.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Cancel", role: .cancel) { finder.cancel() }
                }
                .padding(32)
            } else if finder.lastScan == nil {
                ContentUnavailableView {
                    Label("Find Duplicates", systemImage: "square.on.square")
                } description: {
                    Text("Tidyroll groups exact copies and near-identical shots into piles so you can keep the best one.")
                } actions: {
                    Button("Scan Library") { finder.scan(library.assets) }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                }
            } else if open.isEmpty {
                ContentUnavailableView {
                    Label(sorted > 0 ? "All Piles Sorted" : "No Duplicates", systemImage: "checkmark.circle")
                } description: {
                    Text(sorted > 0 ? "You have been through every pile." : "No lookalike photos were found.")
                } actions: {
                    Button("Scan Again") { finder.scan(library.assets) }
                }
            } else {
                List {
                    Section {
                        ForEach(open, id: \.self) { pile in
                            PileRow(pile: pile)
                        }
                    } header: {
                        Text("^[\(open.count) Pile](inflect: true)")
                    } footer: {
                        if let date = finder.lastScan {
                            Text("Last scanned \(date.formatted(.relative(presentation: .named))). Nothing is deleted until you confirm.")
                        }
                    }
                }
            }
        }
        .navigationTitle("Duplicates")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if finder.lastScan != nil && !finder.isScanning {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Scan Again", systemImage: "arrow.clockwise") { finder.scan(library.assets) }
                }
            }
        }
    }
}

private struct PileRow: View {
    @Environment(PhotoLibrary.self) private var library
    let pile: [String]

    private var summary: String {
        let dates = pile.compactMap { library.byID[$0]?.creationDate }.sorted()
        guard let first = dates.first, let last = dates.last else { return "\(pile.count) photos" }
        let sameDay = Calendar.current.isDate(first, inSameDayAs: last)
        let when = sameDay ? last.formatted(date: .abbreviated, time: .omitted)
                           : "saved \(first.formatted(date: .abbreviated, time: .omitted)) and \(last.formatted(date: .abbreviated, time: .omitted))"
        return "\(pile.count) photos · \(when)"
    }

    var body: some View {
        NavigationLink(value: SwipeList(id: "pile-\(pile[0])", title: "Duplicates", assetIDs: pile)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(pile.prefix(4), id: \.self) { id in
                        AssetThumbnail(id: id, side: 64, cornerRadius: 8)
                    }
                    if pile.count > 4 {
                        Text("+\(pile.count - 4)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                    }
                }
                Text(summary)
                    .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }
}
