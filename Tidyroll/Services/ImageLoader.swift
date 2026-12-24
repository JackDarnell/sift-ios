import AVFoundation
import Photos
import SwiftUI
import UIKit

/// Thin async wrappers around `PHImageManager`.
nonisolated enum ImageLoader {

    enum Quality { case fast, high }

    /// Loads one image for an asset. Returns `nil` if the asset is gone or cannot be decoded.
    static func image(id: String, pixelSize: CGFloat, quality: Quality) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = quality == .fast ? .fastFormat : .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = quality == .high
        let size = CGSize(width: pixelSize, height: pixelSize)
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit,
                                                  options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// Loads a playable item for a video asset.
    static func player(id: String) async -> AVPlayer? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let box: Unchecked<AVPlayerItem?> = await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: Unchecked(item))
            }
        }
        guard let item = box.value else { return nil }
        return await MainActor.run {
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            player.actionAtItemEnd = .none
            return player
        }
    }

    struct Unchecked<T>: @unchecked Sendable {
        let value: T
        init(_ value: T) { self.value = value }
    }
}

/// Shows an asset's image: a quick thumbnail first, then (optionally) a sharp version.
struct AssetImage: View {
    let id: String
    /// Longest edge in points.
    var size: CGFloat = 120
    var contentMode: ContentMode = .fill
    var sharp = false

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: id) {
            image = nil
            let pixels = size * displayScale
            if let quick = await ImageLoader.image(id: id, pixelSize: min(pixels, 400), quality: .fast) {
                image = quick
            }
            if sharp || image == nil, let full = await ImageLoader.image(id: id, pixelSize: pixels, quality: .high) {
                image = full
            }
        }
    }
}

/// A square, rounded thumbnail used in lists and grids.
struct AssetThumbnail: View {
    let id: String?
    var side: CGFloat = 56
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let id {
                Color.clear.overlay { AssetImage(id: id, size: side) }
            } else {
                Rectangle().fill(.quaternary)
                    .overlay { Image(systemName: "photo").foregroundStyle(.tertiary) }
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}
