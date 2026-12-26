import Foundation
import Observation
import Photos

/// An album or smart album the user can sort.
nonisolated struct AlbumInfo: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var count: Int
    var systemImage: String
}

nonisolated struct LibrarySnapshot: Sendable {
    var assets: [AssetItem] = []
    var albums: [AlbumInfo] = []
    var months: [MonthGroup] = []
    var onThisDay: [YearGroup] = []
}

/// The app's view of the system photo library: permission state, an in-memory index of every
/// photo and video, albums, and deletion.
@Observable
final class PhotoLibrary: NSObject, PHPhotoLibraryChangeObserver {
    private(set) var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// Newest first.
    private(set) var assets: [AssetItem] = []
    private(set) var byID: [String: AssetItem] = [:]
    private(set) var albums: [AlbumInfo] = []
    /// Derived once per load, off the main thread, so screens never regroup a large library while drawing.
    private(set) var months: [MonthGroup] = []
    private(set) var onThisDay: [YearGroup] = []
    private(set) var hasLoaded = false

    @ObservationIgnored private var loadGeneration = 0

    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private var reloadTask: Task<Void, Never>?

    var hasFullAccess: Bool { status == .authorized }
    var photoCount: Int { assets.count { !$0.isVideo } }
    var videoCount: Int { assets.count { $0.isVideo } }

    // MARK: Access

    func start() async {
        refreshStatus()
        guard hasFullAccess else { return }
        if !isObserving {
            PHPhotoLibrary.shared().register(self)
            isObserving = true
        }
        await reload()
    }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        await start()
    }

    func refreshStatus() {
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    // MARK: Loading

    func reload() async {
        loadGeneration += 1
        let generation = loadGeneration
        let snapshot = await Self.loadSnapshot()
        // A newer load started while this one ran; let that one win.
        guard generation == loadGeneration else { return }
        if snapshot.assets != assets || !hasLoaded {
            assets = snapshot.assets
            byID = Dictionary(snapshot.assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            months = snapshot.months
        }
        if snapshot.onThisDay != onThisDay { onThisDay = snapshot.onThisDay }
        if snapshot.albums != albums { albums = snapshot.albums }
        hasLoaded = true
    }

    func items(_ ids: [String]) -> [AssetItem] { ids.compactMap { byID[$0] } }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in self.scheduleReload() }
    }

    /// Library changes arrive in bursts; coalesce them into one reload.
    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    @concurrent
    nonisolated private static func loadSnapshot() async -> LibrarySnapshot {
        var snapshot = LibrarySnapshot()

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        snapshot.assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            snapshot.assets.append(AssetItem(
                id: asset.localIdentifier,
                creationDate: asset.creationDate ?? asset.modificationDate ?? .distantPast,
                isVideo: asset.mediaType == .video,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                duration: asset.duration,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                latitude: asset.location?.coordinate.latitude,
                longitude: asset.location?.coordinate.longitude))
        }

        snapshot.months = LibraryGrouping.months(snapshot.assets)
        snapshot.onThisDay = LibraryGrouping.onThisDay(snapshot.assets)

        let smart: [(PHAssetCollectionSubtype, String)] = [
            (.smartAlbumScreenshots, "camera.viewfinder"),
            (.smartAlbumVideos, "video"),
            (.smartAlbumSelfPortraits, "person.crop.square"),
            (.smartAlbumBursts, "square.stack.3d.down.right"),
            (.smartAlbumFavorites, "heart"),
        ]
        for (subtype, symbol) in smart {
            let collections = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)
            collections.enumerateObjects { collection, _, _ in
                let count = PHAsset.fetchAssets(in: collection, options: nil).count
                if count > 0 {
                    snapshot.albums.append(AlbumInfo(id: collection.localIdentifier,
                                                     title: collection.localizedTitle ?? "Album",
                                                     count: count, systemImage: symbol))
                }
            }
        }
        let user = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        user.enumerateObjects { collection, _, _ in
            let count = PHAsset.fetchAssets(in: collection, options: nil).count
            if count > 0 {
                snapshot.albums.append(AlbumInfo(id: collection.localIdentifier,
                                                 title: collection.localizedTitle ?? "Album",
                                                 count: count, systemImage: "rectangle.stack"))
            }
        }
        return snapshot
    }

    /// Asset identifiers in an album, newest first.
    @concurrent
    nonisolated func assetIDs(inAlbum albumID: String) async -> [String] {
        let collections = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil)
        guard let collection = collections.firstObject else { return [] }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var ids: [String] = []
        PHAsset.fetchAssets(in: collection, options: options).enumerateObjects { asset, _, _ in
            ids.append(asset.localIdentifier)
        }
        return ids
    }

    // MARK: Sizes and deletion

    /// On-disk size of each asset, including every resource (Live Photo video, edits, and so on).
    ///
    /// Photos has no public "size" property, so each resource is read through `PHAssetResourceManager`
    /// and its bytes are counted. Only data already on the device is read: an original that lives in
    /// iCloud counts as zero, which matches the space deleting it would actually free here.
    @concurrent
    nonisolated static func fileSizes(_ ids: [String]) async -> [String: Int64] {
        var sizes = await SizeCache.shared.values(for: ids)
        let missing = ids.filter { sizes[$0] == nil }
        guard !missing.isEmpty else { return sizes }

        var resources: [(id: String, resources: [PHAssetResource])] = []
        PHAsset.fetchAssets(withLocalIdentifiers: missing, options: nil).enumerateObjects { asset, _, _ in
            resources.append((asset.localIdentifier, PHAssetResource.assetResources(for: asset)))
        }
        for entry in resources {
            if Task.isCancelled { break }
            var total: Int64 = 0
            for resource in entry.resources { total += await byteCount(of: resource) }
            sizes[entry.id] = total
            await SizeCache.shared.store(total, for: entry.id)
        }
        return sizes
    }

    nonisolated private static func byteCount(of resource: PHAssetResource) async -> Int64 {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        let counter = ByteCounter()
        return await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: resource, options: options) { chunk in
                counter.total += Int64(chunk.count)
            } completionHandler: { _ in
                continuation.resume(returning: counter.total)
            }
        }
    }

    /// Photos delivers a resource's chunks one at a time, so a plain counter is safe here.
    private final class ByteCounter: @unchecked Sendable {
        var total: Int64 = 0
    }

    /// Sizes are costly to measure, so each asset is only measured once per launch.
    private actor SizeCache {
        static let shared = SizeCache()
        private var sizes: [String: Int64] = [:]

        func values(for ids: [String]) -> [String: Int64] {
            var found: [String: Int64] = [:]
            for id in ids { if let size = sizes[id] { found[id] = size } }
            return found
        }

        func store(_ size: Int64, for id: String) { sizes[id] = size }
    }

    /// Asks the system to delete the assets. iOS shows its own confirmation and moves them to Recently Deleted.
    ///
    /// Some assets cannot be deleted by any app (photos synced from a computer, for instance), and one
    /// of those would make the whole request fail, so they are left out.
    /// - Returns: The identifiers that were deleted, or `nil` if the user declined.
    func delete(_ ids: [String]) async throws -> [String]? {
        let deletable = await Self.deletableIDs(ids)
        guard !deletable.isEmpty else { return [] }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: deletable, options: nil))
            }
            return deletable
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return nil
        }
    }

    @concurrent
    nonisolated private static func deletableIDs(_ ids: [String]) async -> [String] {
        var result: [String] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            if asset.canPerform(.delete) { result.append(asset.localIdentifier) }
        }
        return result
    }
}
