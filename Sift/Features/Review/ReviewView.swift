import SwiftUI

/// The safety net: everything marked for deletion, with one last chance to change your mind.
struct ReviewView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// Snapshot taken when the screen opens, so restored items stay visible and can be re-marked.
    @State private var items: [AssetItem] = []
    @State private var sizes: [String: Int64] = [:]
    @State private var isDeleting = false
    @State private var outcome: Outcome?
    @State private var errorMessage: String?

    private struct Outcome { let count: Int; let bytes: Int64; let skipped: Int }
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 3)]

    var body: some View {
        NavigationStack {
            Group {
                if let outcome {
                    ContentUnavailableView {
                        Label("^[\(outcome.count) Item](inflect: true) Deleted", systemImage: "checkmark.circle")
                    } description: {
                        Text("You freed \(outcome.bytes.formatted(.byteCount(style: .file, spellsOutZero: false))). Deleted items stay in Recently Deleted in Photos for 30 days.")
                        if outcome.skipped > 0 {
                            Text("^[\(outcome.skipped) item](inflect: true) could not be deleted by apps (for example, photos synced from a computer) and stayed in your library.")
                        }
                    } actions: {
                        Button("Done") { dismiss() }
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                    }
                } else if items.isEmpty {
                    ContentUnavailableView("Nothing Marked", systemImage: "trash.slash",
                                           description: Text("Items you swipe left on will wait here until you confirm."))
                } else {
                    grid
                }
            }
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .alert("Could Not Delete", isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
                Button("OK") { errorMessage = nil }
            } message: { Text($0) }
        }
        .task {
            items = library.items(store.markedIDs).sorted { $0.creationDate > $1.creationDate }
            sizes = await PhotoLibrary.fileSizes(items.map(\.id))
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(items) { item in
                    let marked = store.verdict(for: item.id) == .marked
                    Button {
                        store.set(marked ? .keep : .marked, for: item)
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { AssetImage(id: item.id, size: 130) }
                            .clipped()
                            .contentShape(.rect)
                            .opacity(marked ? 1 : 0.35)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: marked ? "trash.circle.fill" : "checkmark.circle.fill")
                                    .font(.title2)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, marked ? .red : .green)
                                    .padding(5)
                            }
                            .overlay(alignment: .topLeading) {
                                if item.isVideo {
                                    Image(systemName: "video.fill").font(.caption).foregroundStyle(.white)
                                        .shadow(radius: 2).padding(6)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .contentShape(.rect)
                    .accessibilityLabel("\(item.isVideo ? "Video" : "Photo"), \(item.creationDate.formatted(date: .abbreviated, time: .omitted))")
                    .accessibilityValue(marked ? "Marked for deletion" : "Kept")
                    .accessibilityHint(marked ? "Double tap to keep" : "Double tap to mark for deletion")
                }
            }
            Text("Tap an item to keep it instead.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
        }
        .safeAreaInset(edge: .bottom) { deleteBar }
    }

    private var deleteBar: some View {
        let ids = items.map(\.id).filter { store.verdict(for: $0) == .marked }
        let bytes = ids.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }

        return VStack(spacing: 8) {
            Button(role: .destructive) {
                delete(ids)
            } label: {
                Group {
                    if isDeleting {
                        ProgressView()
                    } else {
                        Text("Delete ^[\(ids.count) Item](inflect: true)")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(ids.isEmpty || isDeleting)

            Text(bytes > 0 ? "Frees about \(bytes.formatted(.byteCount(style: .file)))" : " ")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.top, 10)
    }

    private func delete(_ ids: [String]) {
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                // Sizes load in the background when the screen opens; make sure we have them before the files go.
                if ids.contains(where: { sizes[$0] == nil }) { sizes = await PhotoLibrary.fileSizes(ids) }
                guard let deleted = try await library.delete(ids) else { return }
                let deletedSet = Set(deleted)
                store.confirmDeleted(items.filter { deletedSet.contains($0.id) }, sizes: sizes)
                // Anything iOS will not let an app delete goes back to "kept" so it does not sit here forever.
                for item in items where ids.contains(item.id) && !deletedSet.contains(item.id) {
                    store.set(.keep, for: item)
                }
                outcome = Outcome(count: deleted.count, bytes: deleted.reduce(0) { $0 + (sizes[$1] ?? 0) },
                                  skipped: ids.count - deleted.count)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
