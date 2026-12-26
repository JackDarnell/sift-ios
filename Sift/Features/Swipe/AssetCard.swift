import AVFoundation
import MapKit
import SwiftUI

/// One photo or video in the swipe deck.
struct AssetCard: View {
    let asset: AssetItem
    let isTop: Bool
    /// -1 (fully towards delete) ... +1 (fully towards keep).
    var keepAmount: CGFloat = 0
    /// Set once a swipe is committed: the card confirms the choice before it leaves.
    var outcome: Verdict?
    var onInfo: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ZStack {
                    // A blurred copy fills the letterbox, so wide and tall photos both sit comfortably in the card.
                    AssetImage(id: asset.id, size: 90)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 28)
                        .overlay(Color.black.opacity(0.18))
                        .clipped()
                    AssetImage(id: asset.id, size: max(proxy.size.width, proxy.size.height), contentMode: .fit, sharp: isTop)
                    if asset.isVideo && isTop {
                        VideoCardPlayer(assetID: asset.id)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .overlay(alignment: .topLeading) { stamp("KEEP", color: .green).opacity(outcome == nil ? Double(max(keepAmount, 0)) : 0) }
                .overlay(alignment: .topTrailing) { stamp("DELETE", color: .red).opacity(outcome == nil ? Double(max(-keepAmount, 0)) : 0) }
            }
            caption
        }
        .background(Color(.secondarySystemGroupedBackground))
        .overlay { if let outcome { confirmation(outcome) } }
        .clipShape(.rect(cornerRadius: 28))
        .contentShape(.rect(cornerRadius: 28))
        .shadow(color: .black.opacity(isTop ? 0.12 : 0), radius: 14, y: 6)
    }

    private var caption: some View {
        HStack(spacing: 8) {
            if asset.isVideo {
                Label(Duration.seconds(asset.duration).formatted(.time(pattern: .minuteSecond)), systemImage: "video.fill")
            } else if asset.isScreenshot {
                Image(systemName: "camera.viewfinder")
            }
            Text(asset.creationDate.formatted(date: .abbreviated, time: .shortened))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer()
            if isTop {
                Button(action: onInfo) {
                    Image(systemName: "info.circle").font(.title3)
                }
                .accessibilityLabel("Details")
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// A colour wash and a large symbol, so the result of a swipe is unmistakable.
    private func confirmation(_ outcome: Verdict) -> some View {
        let isKeep = outcome == .keep
        let color: Color = isKeep ? .green : .red
        return ZStack {
            color.opacity(0.55)
            VStack(spacing: 10) {
                Image(systemName: isKeep ? "checkmark" : "trash.fill")
                    .font(.system(size: 54, weight: .bold))
                    .frame(width: 116, height: 116)
                    .background(color, in: .circle)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 5) }
                Text(isKeep ? "Keep" : "Delete")
                    .font(.title2.weight(.bold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
            .transition(.scale(scale: 0.4).combined(with: .opacity))
        }
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    private func stamp(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.title2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 3) }
            .padding(20)
            .accessibilityHidden(true)
    }
}

/// Inline, looping, muted playback for the top card. Tap the speaker to hear it.
private struct VideoCardPlayer: View {
    let assetID: String
    @State private var player: AVPlayer?
    @State private var isMuted = true
    @State private var loopObserver: NSObjectProtocol?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let player {
                PlayerLayerView(player: player)
                Button {
                    isMuted.toggle()
                    player.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .padding(14)
                .accessibilityLabel(isMuted ? "Unmute" : "Mute")
            }
        }
        .task(id: assetID) {
            guard let loaded = await ImageLoader.player(id: assetID) else { return }
            loopObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: loaded.currentItem, queue: .main
            ) { [weak loaded] _ in
                loaded?.seek(to: .zero)
                loaded?.play()
            }
            player = loaded
            loaded.play()
        }
        .onDisappear {
            player?.pause()
            if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        }
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer.player = player
    }
}

/// Size, date and location for one asset.
struct DetailsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let asset: AssetItem

    @State private var bytes: Int64?
    @State private var placeName: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Type", value: asset.isVideo ? "Video" : asset.isScreenshot ? "Screenshot" : "Photo")
                    LabeledContent("Date", value: asset.creationDate.formatted(date: .long, time: .shortened))
                    LabeledContent("Size") {
                        if let bytes { Text(bytes, format: .byteCount(style: .file)) } else { ProgressView() }
                    }
                    LabeledContent("Dimensions", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
                    if asset.isVideo {
                        LabeledContent("Duration",
                                       value: Duration.seconds(asset.duration).formatted(.time(pattern: .minuteSecond)))
                    }
                }
                Section("Location") {
                    if let latitude = asset.latitude, let longitude = asset.longitude {
                        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                        if let placeName { Text(placeName) }
                        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 2500,
                                                                         longitudinalMeters: 2500)),
                            interactionModes: []) {
                            Marker(placeName ?? "Taken here", coordinate: coordinate)
                        }
                        .frame(height: 180)
                        .listRowInsets(EdgeInsets())
                    } else {
                        Text("No location saved with this item.").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                bytes = await PhotoLibrary.fileSizes([asset.id])[asset.id] ?? 0
                if let latitude = asset.latitude, let longitude = asset.longitude,
                   let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)),
                   let item = try? await request.mapItems.first {
                    placeName = item.addressRepresentations?.cityWithContext ?? item.name
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
