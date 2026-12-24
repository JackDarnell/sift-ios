import CoreGraphics
import Foundation
import Observation
import Photos
import UIKit
import Vision

/// Finds duplicate and near-identical photos on device and remembers the result between launches.
@Observable
final class DuplicateFinder {
    private(set) var piles: [[String]] = []
    private(set) var isScanning = false
    private(set) var progress = 0.0
    private(set) var lastScan: Date?

    @ObservationIgnored private var hashes: [String: UInt64] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let cacheURL: URL

    private struct Cache: Codable {
        var piles: [[String]]
        var hashes: [String: UInt64]
        var date: Date
    }

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cacheURL = directory.appending(path: "duplicates.json")
        if let data = try? Data(contentsOf: cacheURL), let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            piles = cache.piles
            hashes = cache.hashes
            lastScan = cache.date
        }
    }

    /// Piles that still have at least two photos in the library.
    func currentPiles(existing: [String: AssetItem]) -> [[String]] {
        piles.map { $0.filter { existing[$0] != nil } }.filter { $0.count > 1 }
    }

    func scan(_ assets: [AssetItem]) {
        guard !isScanning else { return }
        isScanning = true
        progress = 0
        let known = hashes
        task = Task {
            let result = await DuplicateScanEngine.scan(assets: assets, cachedHashes: known) { [weak self] value in
                Task { @MainActor in self?.progress = value }
            }
            if let result, !Task.isCancelled {
                piles = result.piles
                hashes = result.hashes
                lastScan = .now
                let cache = Cache(piles: result.piles, hashes: result.hashes, date: .now)
                try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
            }
            isScanning = false
        }
    }

    func cancel() {
        task?.cancel()
    }
}

/// The background half of the duplicate finder. Everything here runs off the main actor.
nonisolated enum DuplicateScanEngine {

    struct Output: Sendable {
        var piles: [[String]]
        var hashes: [String: UInt64]
    }

    /// Feature print distance below which two neighbouring photos count as the same shot.
    static let featureDistanceThreshold: Float = 0.45

    /// - Returns: `nil` if the scan was cancelled.
    @concurrent
    static func scan(assets: [AssetItem], cachedHashes: [String: UInt64],
                     progress: @Sendable (Double) -> Void) async -> Output? {
        let photos = assets.filter { !$0.isVideo }
        var phAssets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: photos.map(\.id), options: nil).enumerateObjects { asset, _, _ in
            phAssets[asset.localIdentifier] = asset
        }

        // Pass 1: a cheap perceptual hash for every photo (cached between scans).
        var hashes: [String: UInt64] = [:]
        var prints: [Fingerprint] = []
        for (index, photo) in photos.enumerated() {
            if Task.isCancelled { return nil }
            if index % 25 == 0 { progress(0.7 * Double(index) / Double(max(photos.count, 1))) }
            var hash = cachedHashes[photo.id]
            if hash == nil, let asset = phAssets[photo.id] {
                hash = autoreleasepool { thumbnail(asset, side: 64).flatMap(differenceHash) }
            }
            guard let hash else { continue }
            hashes[photo.id] = hash
            let aspect = photo.pixelHeight > 0 ? Double(photo.pixelWidth) / Double(photo.pixelHeight) : 1
            prints.append(Fingerprint(id: photo.id, date: photo.creationDate, hash: hash, aspect: aspect))
        }

        // Pass 2: compare neighbours in time with Vision feature prints, computed only where needed.
        let candidateCount = max(DuplicateClustering.candidatePairs(prints).count, 1)
        var features: [String: VNFeaturePrintObservation?] = [:]
        var featureOrder: [String] = []
        var compared = 0
        var cancelled = false

        func feature(_ id: String) -> VNFeaturePrintObservation? {
            if let known = features[id] { return known }
            let observation = autoreleasepool {
                phAssets[id].flatMap { thumbnail($0, side: 320) }.flatMap(featurePrint)
            }
            features[id] = .some(observation)
            featureOrder.append(id)
            // Comparisons run in time order, so old prints are not needed again; keep memory flat on big libraries.
            if featureOrder.count > 400 {
                for stale in featureOrder.prefix(200) { features[stale] = nil }
                featureOrder.removeFirst(200)
            }
            return observation
        }

        let piles = DuplicateClustering.piles(prints) { a, b in
            if cancelled || Task.isCancelled { cancelled = true; return false }
            compared += 1
            if compared % 10 == 0 { progress(0.7 + 0.3 * Double(compared) / Double(candidateCount)) }
            if let first = feature(a.id), let second = feature(b.id) {
                var distance: Float = .infinity
                if (try? first.computeDistance(&distance, to: second)) != nil {
                    return distance < featureDistanceThreshold
                }
            }
            // Vision unavailable: fall back to comparing the perceptual hashes.
            return DuplicateClustering.hammingDistance(a.hash, b.hash) <= DuplicateClustering.hashFallbackThreshold
        }
        if cancelled { return nil }
        progress(1)
        return Output(piles: piles, hashes: hashes)
    }

    private static func thumbnail(_ asset: PHAsset, side: CGFloat) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var result: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                              contentMode: .aspectFit, options: options) { image, _ in
            result = image?.cgImage
        }
        return result
    }

    static func differenceHash(_ image: CGImage) -> UInt64? {
        var pixels = [UInt8](repeating: 0, count: 72)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 9, height: 8, bitsPerComponent: 8,
                                          bytesPerRow: 9, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 9, height: 8))
            return true
        }
        return drawn ? DuplicateClustering.differenceHash(luminance: pixels) : nil
    }

    private static func featurePrint(_ image: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        return request.results?.first
    }
}
