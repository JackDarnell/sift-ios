import Charts
import SwiftUI

/// What the cleanup has achieved so far.
struct StatsView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingReview = false

    var body: some View {
        let months = library.months
        let completed = StatsSummary.completedMonths(months, decided: store.decidedIDs)
        let history = StatsSummary.monthlyDeletions(store.deletions)

        List {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: dynamicTypeSize.isAccessibilitySize ? 1 : horizontalSizeClass == .regular ? 4 : 2), spacing: 12) {
                    StatTile(title: "Swiped", value: store.swipedCount.formatted(), symbol: "hand.draw", tint: .blue)
                    StatTile(title: "Kept", value: store.keptCount.formatted(), symbol: "checkmark", tint: .green)
                    StatTile(title: "Deleted", value: store.deletedCount.formatted(), symbol: "trash.fill", tint: .red)
                    StatTile(title: "Space Freed", value: store.bytesFreed.formatted(.byteCount(style: .file, spellsOutZero: false)),
                             symbol: "internaldrive.fill", tint: .orange)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section("Deleted, Last 6 Months") {
                if store.deletions.isEmpty {
                    Text("Your deletions will be charted here once you confirm your first review.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Chart(history) { entry in
                        BarMark(x: .value("Month", entry.month, unit: .month), y: .value("Deleted", entry.count))
                            .foregroundStyle(.red.gradient)
                            .cornerRadius(4)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month)) { _ in
                            AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                        }
                    }
                    .frame(height: 160)
                    .padding(.vertical, 8)
                    .accessibilityLabel("Items deleted per month")
                }
            }

            Section("Library") {
                LabeledContent("Photos", value: library.photoCount.formatted())
                LabeledContent("Videos", value: library.videoCount.formatted())
                LabeledContent("Months Finished", value: "\(completed) of \(months.count)")
                if store.markedCount > 0 {
                    Button { showingReview = true } label: {
                        LabeledContent("Waiting for Review", value: store.markedCount.formatted())
                    }
                }
            }

            Section {
                Label("Everything happens on this device. Sift has no account, no ads and no tracking.",
                      systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Stats")
        .sheet(isPresented: $showingReview) { ReviewView() }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(minHeight: 26)
                .accessibilityHidden(true)
            Text(value)
                .font(.title.bold().monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}
