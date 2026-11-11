import SwiftUI
import Photos
import Observation

#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
extension Image {
    init(platformImage: NSImage) { self.init(nsImage: platformImage) }
}
extension NSImage {
    var cgImageValue: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}
#else
import UIKit
typealias PlatformImage = UIImage
extension Image {
    init(platformImage: UIImage) { self.init(uiImage: platformImage) }
}
extension UIImage {
    var cgImageValue: CGImage? { cgImage }
}
#endif

// Smart album subtypes shown under "Regular Albums" (excludes media-type filters and Recents)
let regularSmartAlbumSubtypes: Set<PHAssetCollectionSubtype> = [
    .smartAlbumUserLibrary,
    .smartAlbumFavorites,
]

// MARK: - Cluster

/// Photos taken together that are sorted as one: swiping the cluster moves
/// every photo still in it.
struct PhotoCluster {
    /// Everyone who started in the cluster, oldest first
    let members: [PHAsset]
    /// Those not yet discarded during review
    var remaining: [PHAsset]

    init(members: [PHAsset]) {
        self.members = members
        remaining = members
    }
}

// MARK: - Photo Sorter

/// Walks the photo library newest-first and applies sort actions to the
/// current photo. Shared by the iOS swipe UI and the macOS keyboard UI.
@Observable
final class PhotoSorter {
    static let forDeletionTitle = "ForDeletion"
    /// Delete removes photos from the library right away (to Recently
    /// Deleted) instead of collecting them in ForDeletion. Off: the system
    /// asks to confirm every deletion, so they're batched in ForDeletion.
    static let deletesForReal = false

    private(set) var currentImage: PlatformImage? = nil
    private(set) var currentAlbums: [String] = []
    /// Width ÷ height of the current photo, known before its image finishes loading
    private(set) var currentAspect: CGFloat = 3.0 / 4.0
    private(set) var currentIndex: Int = 0
    private(set) var lastError: String? = nil
    /// The burst-like group the current photo belongs to, if any
    private(set) var cluster: PhotoCluster? = nil

    var count: Int { result?.count ?? 0 }
    var isLoaded: Bool { result != nil }
    var canUndo: Bool { !history.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    /// True when the card stands for several photos at once
    var showsCluster: Bool { (cluster?.remaining.count ?? 0) >= 2 }

    /// Finds the group a photo belongs to (oldest first), if any
    var groupLookup: ((PHAsset) -> [PHAsset]?)? = nil

    private var result: PHFetchResult<PHAsset>? = nil
    private var forDeletionAlbum: PHAssetCollection? = nil
    private var history: [Step] = []
    /// Steps undone since the last new action, most recent last
    private var redoStack: [Step] = []
    /// Photos already sorted as part of a cluster, skipped when moving on
    private var consumed: Set<String> = []

    private struct Step {
        enum Kind { case sort, discard }
        let kind: Kind
        let index: Int
        let assets: [PHAsset]
        let action: SortAction
        /// The cluster as it was before this step
        let cluster: PhotoCluster?
    }

    private let targetSize: CGSize
    private let contentMode: PHImageContentMode
    // Where the last session left off, so sorting resumes on the same photo
    static let positionKey = "pinwheel.lastAssetID"

    init(targetSize: CGSize, contentMode: PHImageContentMode) {
        self.targetSize = targetSize
        self.contentMode = contentMode
    }

    private var currentAsset: PHAsset? {
        guard let result, result.count > 0 else { return nil }
        return result.object(at: currentIndex % result.count)
    }

    /// The photo on the card: the newest one left in the cluster, or the current photo
    private var displayAsset: PHAsset? {
        cluster?.remaining.last ?? currentAsset
    }

    /// Changes whenever a different photo goes on the card
    var displayID: String? { displayAsset?.localIdentifier }

    /// Photos are loaded this large once the user zooms in
    static let detailSize = CGSize(width: 4096, height: 4096)
    private var detailRequestedFor: String? = nil

    /// Swaps in a sharper copy of the photo on the card, for zooming.
    func loadDetail() {
        guard let asset = displayAsset, detailRequestedFor != asset.localIdentifier else { return }
        let id = asset.localIdentifier
        detailRequestedFor = id
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .highQualityFormat
        opts.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(
            for: asset, targetSize: PhotoSorter.detailSize, contentMode: .aspectFit, options: opts
        ) { image, _ in
            DispatchQueue.main.async {
                guard let image, self.displayAsset?.localIdentifier == id else { return }
                self.currentImage = image
            }
        }
    }

    // MARK: Access

    /// Asks for library access if needed; `completion` runs on the main thread.
    static func requestAccess(_ completion: @escaping (Bool) -> Void) {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited:
            completion(true)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                DispatchQueue.main.async {
                    completion(status == .authorized || status == .limited)
                }
            }
        default:
            completion(false)
        }
    }

    // MARK: Loading

    func loadIfNeeded() {
        guard result == nil else { return }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let fetched = PHAsset.fetchAssets(with: .image, options: opts)
        result = fetched
        currentIndex = 0
        if let id = UserDefaults.standard.string(forKey: PhotoSorter.positionKey),
           let saved = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject {
            let idx = fetched.index(of: saved)
            if idx != NSNotFound { currentIndex = idx }
        }
        loadCurrentPhoto()
        ensureForDeletionAlbum()
    }

    private func loadCurrentPhoto() {
        currentImage = nil
        detailRequestedFor = nil
        currentAlbums = []
        guard let current = currentAsset else { return }
        UserDefaults.standard.set(current.localIdentifier, forKey: PhotoSorter.positionKey)
        if cluster == nil { cluster = lookUpCluster(for: current) }
        guard let asset = displayAsset else { return }
        let id = asset.localIdentifier
        if asset.pixelWidth > 0, asset.pixelHeight > 0 {
            currentAspect = CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
        }
        fetchAlbumMemberships(for: asset)

        let opts = PHImageRequestOptions()
        opts.deliveryMode = .opportunistic
        opts.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: contentMode,
            options: opts
        ) { image, _ in
            DispatchQueue.main.async {
                // Ignore late results for a photo the user already moved past,
                // and don't cover up the sharper copy loaded for zooming
                guard let image, self.displayAsset?.localIdentifier == id,
                      self.detailRequestedFor != id else { return }
                self.currentImage = image
            }
        }
    }

    private func fetchAlbumMemberships(for asset: PHAsset) {
        let id = asset.localIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            var names: [String] = []
            PHAssetCollection
                .fetchAssetCollectionsContaining(asset, with: .album, options: nil)
                .enumerateObjects { col, _, _ in
                    let title = col.localizedTitle ?? ""
                    if !title.isEmpty, title != PhotoSorter.forDeletionTitle { names.append(title) }
                }
            PHAssetCollection
                .fetchAssetCollectionsContaining(asset, with: .smartAlbum, options: nil)
                .enumerateObjects { col, _, _ in
                    if regularSmartAlbumSubtypes.contains(col.assetCollectionSubtype),
                       let title = col.localizedTitle { names.append(title) }
                }
            DispatchQueue.main.async {
                guard self.displayAsset?.localIdentifier == id else { return }
                self.currentAlbums = names
            }
        }
    }

    // MARK: Clusters

    private func lookUpCluster(for asset: PHAsset) -> PhotoCluster? {
        guard let group = groupLookup?(asset)?.filter({ !consumed.contains($0.localIdentifier) }),
              group.count >= 2,
              group.contains(where: { $0.localIdentifier == asset.localIdentifier }) else { return nil }
        return PhotoCluster(members: group)
    }

    /// Looks up the current photo's group again (say, after a scan found it),
    /// unless the user has already started reviewing it.
    func refreshCluster() {
        guard let current = currentAsset, cluster.map({ $0.remaining.count == $0.members.count }) ?? true else { return }
        let found = lookUpCluster(for: current)
        guard found?.members.map(\.localIdentifier) != cluster?.members.map(\.localIdentifier) else { return }
        cluster = found
        loadCurrentPhoto()
    }

    /// Sends the photos marked during review to ForDeletion. The rest stay
    /// in the cluster; if none are left, sorting moves on.
    func discard(_ assets: [PHAsset]) {
        redoStack = []
        record(discarding: assets)
    }

    private func record(discarding assets: [PHAsset]) {
        guard let before = cluster, !assets.isEmpty else { return }
        let ids = Set(assets.map(\.localIdentifier))
        let step = Step(kind: .discard, index: currentIndex, assets: assets, action: .delete, cluster: before)
        if PhotoSorter.deletesForReal {
            deletePermanently(assets, restoring: step)
        } else {
            perform(.delete, on: assets, undoing: false)
            history.append(step)
        }
        cluster?.remaining.removeAll { ids.contains($0.localIdentifier) }
        if cluster?.remaining.isEmpty == true { advance() } else { loadCurrentPhoto() }
    }

    // MARK: ForDeletion album

    /// How many photos are waiting in ForDeletion
    private(set) var forDeletionCount = 0

    func refreshForDeletionCount() {
        guard let forDeletionAlbum else { forDeletionCount = 0; return }
        forDeletionCount = PHAsset.fetchAssets(in: forDeletionAlbum, options: nil).count
    }

    /// Really deletes everything in ForDeletion. The system asks the user to
    /// confirm, and the photos go to Recently Deleted. `completion` gets the
    /// number deleted (0 if the user said no).
    func emptyForDeletion(completion: @escaping (Int) -> Void) {
        guard let forDeletionAlbum else { completion(0); return }
        let assets = PHAsset.fetchAssets(in: forDeletionAlbum, options: nil)
        var doomed: [PHAsset] = []
        assets.enumerateObjects { asset, _, _ in doomed.append(asset) }
        guard !doomed.isEmpty else { completion(0); return }

        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(doomed as NSArray)
        } completionHandler: { success, error in
            DispatchQueue.main.async {
                guard success else {
                    // Saying no in the system's dialog isn't an error worth reporting
                    if (error as? PHPhotosError)?.code != .userCancelled {
                        self.lastError = error?.localizedDescription ?? "Couldn't delete the photos."
                    }
                    completion(0)
                    return
                }
                self.forget(doomed)
                self.refreshForDeletionCount()
                completion(doomed.count)
            }
        }
    }

    /// Deletes photos from the library (the system asks first). The sorter
    /// has already moved on; if the user says no, it goes back to `step`'s
    /// photo as it was. Deletions can't be undone here, only recovered from
    /// Recently Deleted.
    private func deletePermanently(_ assets: [PHAsset], restoring step: Step) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        } completionHandler: { success, error in
            DispatchQueue.main.async {
                if success {
                    self.forget(assets)
                    return
                }
                if (error as? PHPhotosError)?.code != .userCancelled {
                    self.lastError = error?.localizedDescription ?? "Couldn't delete the photo."
                }
                self.currentIndex = step.index
                self.cluster = step.cluster
                if let members = step.cluster?.members {
                    self.consumed.subtract(members.map(\.localIdentifier))
                }
                self.loadCurrentPhoto()
            }
        }
    }

    /// Drops deleted photos from sorting: they're skipped from now on, and
    /// undo/redo steps that involve them are dropped.
    private func forget(_ deleted: [PHAsset]) {
        let ids = Set(deleted.map(\.localIdentifier))
        consumed.formUnion(ids)
        let touchesDeleted = { (step: Step) in step.assets.contains { ids.contains($0.localIdentifier) } }
        history.removeAll(where: touchesDeleted)
        redoStack.removeAll(where: touchesDeleted)
        // A cluster whose kept photos all survived stays on screen, even if
        // the photo sorting had reached was one of the deleted ones
        if let c = cluster, !c.remaining.contains(where: { ids.contains($0.localIdentifier) }) { return }
        if let current = currentAsset, ids.contains(current.localIdentifier) {
            cluster = nil
            advance()
        } else if cluster != nil {
            cluster = nil
            loadCurrentPhoto()
        }
    }

    private func ensureForDeletionAlbum() {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title = %@", PhotoSorter.forDeletionTitle)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts)
        if let album = existing.firstObject {
            forDeletionAlbum = album
            refreshForDeletionCount()
            return
        }
        PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: PhotoSorter.forDeletionTitle)
        } completionHandler: { success, _ in
            guard success else { return }
            let created = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts)
            DispatchQueue.main.async { self.forDeletionAlbum = created.firstObject }
        }
    }

    // MARK: Actions

    /// Applies `action` to the current photo (or every photo left in its
    /// cluster) and moves to the next one.
    func apply(_ action: SortAction) {
        redoStack = []
        record(action)
    }

    private func record(_ action: SortAction) {
        guard let current = currentAsset else { return }
        let assets = cluster?.remaining ?? [current]
        let step = Step(kind: .sort, index: currentIndex, assets: assets, action: action, cluster: cluster)
        if action == .delete, PhotoSorter.deletesForReal {
            advance()
            deletePermanently(assets, restoring: step)
            return
        }
        perform(action, on: assets, undoing: false)
        history.append(step)
        advance()
    }

    /// Re-applies the most recently undone step.
    func redo() {
        guard let step = redoStack.popLast() else { return }
        currentIndex = step.index
        cluster = step.cluster
        switch step.kind {
        case .sort:    record(step.action)
        case .discard: record(discarding: step.assets)
        }
    }

    /// Reverts the most recent action and returns to that photo or cluster.
    func undo() {
        guard let last = history.popLast() else { return }
        redoStack.append(last)
        perform(last.action, on: last.assets, undoing: true)
        currentIndex = last.index
        cluster = last.cluster
        if let members = last.cluster?.members {
            consumed.subtract(members.map(\.localIdentifier))
        }
        loadCurrentPhoto()
    }

    /// Moves past the current photo or cluster, skipping photos that were
    /// already sorted with a cluster.
    private func advance() {
        if let members = cluster?.members {
            consumed.formUnion(members.map(\.localIdentifier))
        }
        cluster = nil
        guard let result, count > 0 else { return }
        for _ in 0..<count {
            currentIndex = (currentIndex + 1) % count
            if !consumed.contains(result.object(at: currentIndex).localIdentifier) { break }
        }
        loadCurrentPhoto()
    }

    private func perform(_ action: SortAction, on assets: [PHAsset], undoing: Bool) {
        let album: PHAssetCollection?
        switch action {
        case .addToAlbum(let id, _):
            album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
            if album == nil { lastError = "Album “\(action.label)” no longer exists." }
        case .delete:
            album = forDeletionAlbum
            if album == nil { lastError = "The \(PhotoSorter.forDeletionTitle) album isn't ready yet." }
        case .hide:
            album = nil
        case .skip, .pick:
            return
        }
        if case .hide = action {} else if album == nil { return }

        PHPhotoLibrary.shared().performChanges {
            if let album {
                guard let req = PHAssetCollectionChangeRequest(for: album) else { return }
                if undoing { req.removeAssets(assets as NSArray) }
                else       { req.addAssets(assets as NSArray) }
            } else {
                for asset in assets { PHAssetChangeRequest(for: asset).isHidden = !undoing }
            }
        } completionHandler: { success, error in
            guard !success else {
                if case .delete = action { DispatchQueue.main.async { self.refreshForDeletionCount() } }
                return
            }
            DispatchQueue.main.async {
                self.lastError = error?.localizedDescription ?? "The photo library change failed."
            }
        }
    }

    func clearError() { lastError = nil }
}
