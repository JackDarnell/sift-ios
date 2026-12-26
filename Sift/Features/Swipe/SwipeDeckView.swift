import SwiftUI

/// The core interaction: one card at a time, right to keep, left to mark for deletion.
struct SwipeDeckView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(DecisionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let list: SwipeList

    @State private var deck: DeckState?
    @State private var drag: CGSize = .zero
    @State private var details: AssetItem?
    @State private var showingReview = false
    @State private var feedback = 0
    /// Cards that have been decided and are still flying off. They sit above the deck and ignore
    /// touches, so the next card can be swiped straight away.
    @State private var departing: [Departure] = []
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
        .task(id: deck?.index) { await preloadUpcoming() }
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
            AssetCard(asset: current, isTop: true, keepAmount: drag.width / threshold) { details = current }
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
            ForEach(departing) { departure in
                DepartingCard(departure: departure, distance: exitDistance, reduceMotion: reduceMotion) {
                    departing.removeAll { $0.id == departure.id }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                drag = value.translation
            }
            .onEnded { value in
                let travel = abs(value.translation.width) > threshold
                    ? value.translation.width : value.predictedEndTranslation.width
                if abs(travel) > threshold, abs(value.translation.width) > 40 {
                    commit(travel > 0 ? .keep : .marked)
                } else {
                    withAnimation(.spring(duration: 0.3)) { drag = .zero }
                }
            }
    }

    /// Records the choice and moves on at once. The decided card carries on off-screen in the
    /// direction it was sent (right to keep, left to delete) as a `DepartingCard`, so nothing
    /// waits on the animation and quick swipes are never dropped.
    private func commit(_ verdict: Verdict) {
        guard let id = deck?.current, let asset = library.byID[id] else { return }
        feedback += 1
        if verdict == .keep { keepBump += 1 } else { trashBump += 1 }
        departing.append(Departure(asset: asset, verdict: verdict, start: drag))
        store.set(verdict, for: asset)
        if swipesMade < 3 { swipesMade += 1 }
        withoutAnimation {
            deck?.decide(verdict)
            drag = .zero
        }
    }

    private func undo() {
        guard let id = deck?.undo() else { return }
        // Bring the card back from the side it left by.
        let wasKept = store.verdict(for: id) == .keep
        store.clear([id])
        feedback += 1
        departing.removeAll()
        guard !reduceMotion else { return }
        withoutAnimation { drag = CGSize(width: wasKept ? exitDistance : -exitDistance, height: 0) }
        withAnimation(.spring(duration: 0.3)) { drag = .zero }
    }

    /// Warms the image cache a few cards ahead, so quick swiping never lands on a blank card.
    private func preloadUpcoming() async {
        guard let deck else { return }
        let upcoming = deck.queue.dropFirst(deck.index + 1).prefix(4)
        for id in upcoming where ImageLoader.cached(id) == nil {
            if Task.isCancelled { return }
            if let image = await ImageLoader.image(id: id, pixelSize: 400 * displayScale, quality: .fast) {
                ImageLoader.remember(image, for: id)
            }
        }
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

/// A card that has just been decided, on its way out.
private struct Departure: Identifiable {
    let id = UUID()
    let asset: AssetItem
    let verdict: Verdict
    /// Where the finger let go, so the exit continues from there.
    let start: CGSize
}

/// Shows the decided card with its green tick or red trash and slides it off the side it was sent to.
private struct DepartingCard: View {
    let departure: Departure
    let distance: CGFloat
    let reduceMotion: Bool
    let onFinished: () -> Void

    @State private var offset: CGSize
    @State private var opacity = 1.0

    init(departure: Departure, distance: CGFloat, reduceMotion: Bool, onFinished: @escaping () -> Void) {
        self.departure = departure
        self.distance = distance
        self.reduceMotion = reduceMotion
        self.onFinished = onFinished
        _offset = State(initialValue: departure.start)
    }

    var body: some View {
        AssetCard(asset: departure.asset, isTop: false, outcome: departure.verdict)
            .offset(offset)
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset.width) / 22), anchor: .bottom)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(.easeIn(duration: reduceMotion ? 0.15 : 0.24)) {
                    if reduceMotion {
                        opacity = 0
                    } else {
                        offset = CGSize(width: departure.verdict == .keep ? distance : -distance, height: offset.height)
                    }
                } completion: {
                    onFinished()
                }
            }
    }
}
