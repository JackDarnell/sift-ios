import SwiftUI

/// The core interaction: one card at a time, right to keep, left to mark for deletion.
struct SwipeDeckView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let list: SwipeList

    @State private var deck: DeckState?
    @State private var drag: CGSize = .zero
    @State private var isCommitting = false
    @State private var details: AssetItem?
    @State private var showingReview = false
    @State private var feedback = 0
    /// The committed choice, shown on the card while it leaves.
    @State private var outcome: Verdict?
    @State private var exitScale: CGFloat = 1
    @State private var exitOpacity: Double = 1
    @State private var cardSize: CGSize = .zero
    @State private var trailingInset: CGFloat = 0
    @State private var keepBump = 0
    @State private var trashBump = 0
    @AppStorage("swipesMade") private var swipesMade = 0

    /// Horizontal travel, in points, that commits a swipe.
    private let threshold: CGFloat = 110
    /// Far enough to clear the widest iPad in landscape.
    private let exitDistance: CGFloat = 1500

    var body: some View {
        VStack(spacing: 16) {
            if let deck {
                if let current = deck.current.flatMap({ library.byID[$0] }) {
                    let next = deck.next.flatMap { library.byID[$0] }
                    progressHeader(deck)
                    if verticalSizeClass == .compact {
                        // Landscape iPhone: there is no room under the card, so the buttons sit on
                        // the side each swipe goes to.
                        HStack(spacing: 20) {
                            deleteControl
                            cards(current: current, next: next)
                            VStack(spacing: 4) {
                                keepControl
                                undoControl(deck)
                            }
                        }
                    } else {
                        cards(current: current, next: next)
                            .frame(maxWidth: 760)
                        controls(deck)
                    }
                } else {
                    finished(deck)
                }
            } else {
                ProgressView()
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { trailingInset = $0 }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingReview = true } label: {
                    if dynamicTypeSize.isAccessibilitySize && store.markedCount > 0 {
                        // The system badge grows until it hides the button at these sizes, so the
                        // count sits beside the symbol instead.
                        HStack(spacing: 4) {
                            Image(systemName: "trash").symbolEffect(.bounce, value: trashBump)
                            Text(store.markedCount.formatted()).fontWeight(.semibold).monospacedDigit()
                        }
                        .foregroundStyle(.red)
                    } else {
                        Label("Review Marked Items", systemImage: "trash")
                            .symbolEffect(.bounce, value: trashBump)
                    }
                }
                .badge(dynamicTypeSize.isAccessibilitySize ? 0 : store.markedCount)
                .accessibilityLabel("Review Marked Items")
                .accessibilityValue("^[\(store.markedCount) item](inflect: true)")
                .disabled(store.markedCount == 0)
            }
        }
        // The photo is the content here. Past this size the caption and buttons would squeeze it
        // out, so the chrome stops growing (the sheets below still scale fully).
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sheet(item: $details) { DetailsSheet(asset: $0) }
        .sheet(isPresented: $showingReview) { ReviewView() }
        .sensoryFeedback(.impact(weight: .light), trigger: feedback)
        .onAppear {
            if deck == nil {
                deck = DeckState(assetIDs: list.assetIDs.filter { library.byID[$0] != nil }, decided: store.decidedIDs)
            }
        }
        .onChange(of: library.assets) { _, assets in
            deck?.remove(missing: Set(assets.map(\.id)))
        }
    }

    // MARK: Pieces

    private func progressHeader(_ deck: DeckState) -> some View {
        VStack(spacing: 6) {
            ProgressView(value: Double(deck.completed), total: Double(max(deck.total, 1)))
            if verticalSizeClass != .compact {
                Text("\(deck.completed + 1) of \(deck.total)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(deck.completed + 1) of \(deck.total)")
    }

    private func cards(current: AssetItem, next: AssetItem?) -> some View {
        ZStack {
            if let next {
                AssetCard(asset: next, isTop: false)
                    .scaleEffect(0.94 + 0.06 * min(abs(drag.width) / threshold, 1))
                    .id(next.id)
                    .accessibilityHidden(true)
            }
            AssetCard(asset: current, isTop: true, keepAmount: drag.width / threshold, outcome: outcome) { details = current }
                .scaleEffect(exitScale)
                .opacity(exitOpacity)
                .offset(drag)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag.width) / 22), anchor: .bottom)
                .id(current.id)
                .gesture(swipeGesture)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in details = current })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityDescription(current))
                .accessibilityHint("Swipe right to keep, left to mark for deletion")
                .accessibilityAction(named: "Keep") { commit(.keep) }
                .accessibilityAction(named: "Mark for Deletion") { commit(.marked) }
                .accessibilityAction(named: "Show Details") { details = current }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
    }

    /// Roughly where the trash button in the toolbar sits, relative to the middle of the card.
    private var trashOffset: CGSize {
        if trailingInset > 60 {
            // iPhone Duo: the system moves the toolbar into a strip down the trailing edge.
            return CGSize(width: cardSize.width / 2 + trailingInset / 2 + 16, height: -cardSize.height / 2 + 150)
        }
        return CGSize(width: cardSize.width / 2 - 24, height: -(cardSize.height / 2 + 64))
    }

    /// Portrait and iPad: a row of buttons under the card.
    private func controls(_ deck: DeckState) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 30) {
                deleteControl
                undoControl(deck)
                keepControl
            }
            if swipesMade < 3 {
                Text("Swipe right to keep, left to delete. Nothing is removed until you review.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
        }
    }

    private var deleteControl: some View {
        control("Delete", systemImage: "trash", tint: .red, large: true) { commit(.marked) }
    }

    private var keepControl: some View {
        control("Keep", systemImage: "checkmark", tint: .green, large: true, bump: keepBump) { commit(.keep) }
    }

    private func undoControl(_ deck: DeckState) -> some View {
        control("Undo", systemImage: "arrow.uturn.backward", tint: nil, large: false) { undo() }
            .disabled(!deck.canUndo)
    }

    private func control(_ title: String, systemImage: String, tint: Color?, large: Bool, bump: Int = 0,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font((large ? Font.title2 : .body).weight(.semibold))
                    .symbolEffect(.bounce, value: bump)
                    .foregroundStyle(tint ?? .primary)
                    .frame(width: large ? 64 : 48, height: large ? 64 : 48)
                    .glassEffect(.regular.interactive(), in: .circle)
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 64)
            .padding(.top, large ? 0 : 8)
        }
        .buttonStyle(.plain)
        .disabled(isCommitting)
        .accessibilityLabel(title == "Delete" ? "Mark for Deletion" : title)
        // The tick symbol would otherwise make VoiceOver announce the Keep button as "selected".
        .accessibilityRemoveTraits(.isSelected)
    }

    private func finished(_ deck: DeckState) -> some View {
        ContentUnavailableView {
            Label(deck.total == 0 ? "Already Sorted" : "All Done", systemImage: "checkmark.circle")
        } description: {
            if deck.total == 0 {
                Text("You have already been through everything in this list.")
            } else {
                Text("You kept \(deck.keptInSession) and marked \(deck.markedInSession) for deletion.")
            }
        } actions: {
            if store.markedCount > 0 {
                Button("Review ^[\(store.markedCount) Marked Item](inflect: true)") { showingReview = true }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
            }
            if deck.canUndo {
                Button("Undo Last Swipe") { undo() }
            }
            if !list.assetIDs.isEmpty {
                Button("Sort This List Again") {
                    store.clear(list.assetIDs)
                    self.deck = DeckState(assetIDs: list.assetIDs.filter { library.byID[$0] != nil })
                }
            }
            Button("Done") { dismiss() }
        }
    }

    // MARK: Behaviour

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !isCommitting else { return }
                drag = value.translation
            }
            .onEnded { value in
                guard !isCommitting else { return }
                let travel = abs(value.translation.width) > threshold
                    ? value.translation.width : value.predictedEndTranslation.width
                if abs(travel) > threshold, abs(value.translation.width) > 40 {
                    commit(travel > 0 ? .keep : .marked)
                } else {
                    withAnimation(.spring(duration: 0.3)) { drag = .zero }
                }
            }
    }

    /// A committed swipe plays in two beats: the card confirms the choice (green tick or red trash),
    /// then a kept card flies off to the right while a deleted one shrinks into the trash button.
    private func commit(_ verdict: Verdict) {
        guard !isCommitting, let id = deck?.current, let asset = library.byID[id] else { return }
        isCommitting = true
        feedback += 1
        let isKeep = verdict == .keep
        if isKeep { keepBump += 1 }

        withAnimation(.spring(duration: 0.2, bounce: 0.35)) {
            outcome = verdict
            if !reduceMotion {
                drag = CGSize(width: isKeep ? max(drag.width, 44) : min(drag.width, -44), height: drag.height)
            }
        } completion: {
            withAnimation(.easeIn(duration: reduceMotion ? 0.15 : 0.28)) {
                if reduceMotion {
                    exitOpacity = 0
                } else if isKeep {
                    drag = CGSize(width: exitDistance, height: drag.height)
                } else {
                    drag = trashOffset
                    exitScale = 0.06
                    exitOpacity = 0
                }
            } completion: {
                store.set(verdict, for: asset)
                if !isKeep { trashBump += 1 }
                if swipesMade < 3 { swipesMade += 1 }
                withoutAnimation {
                    deck?.decide(verdict)
                    resetCard()
                }
                isCommitting = false
            }
        }
    }

    private func undo() {
        guard !isCommitting, let id = deck?.undo() else { return }
        // Bring the card back from where it went: the right edge if kept, the trash if marked.
        let wasKept = store.verdict(for: id) == .keep
        store.clear([id])
        feedback += 1
        guard !reduceMotion else { return }
        withoutAnimation {
            if wasKept {
                drag = CGSize(width: exitDistance, height: 0)
            } else {
                drag = trashOffset
                exitScale = 0.06
                exitOpacity = 0
            }
        }
        withAnimation(.spring(duration: 0.38)) { resetCard() }
    }

    private func resetCard() {
        drag = .zero
        outcome = nil
        exitScale = 1
        exitOpacity = 1
    }

    private func withoutAnimation(_ body: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, body)
    }

    private func accessibilityDescription(_ asset: AssetItem) -> String {
        let kind = asset.isVideo ? "Video" : asset.isScreenshot ? "Screenshot" : "Photo"
        return "\(kind), \(asset.creationDate.formatted(date: .long, time: .shortened))"
    }
}
