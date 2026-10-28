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

// MARK: - Photo Sorter

/// Walks the photo library newest-first and applies sort actions to the
/// current photo. Shared by the iOS swipe UI and the macOS keyboard UI.
@Observable
final class PhotoSorter {
    static let forDeletionTitle = "ForDeletion"

    private(set) var currentImage: PlatformImage? = nil
    private(set) var currentAlbums: [String] = []
    /// Width ÷ height of the current photo, known before its image finishes loading
    private(set) var currentAspect: CGFloat = 3.0 / 4.0
    private(set) var currentIndex: Int = 0
    private(set) var lastError: String? = nil

    var count: Int { result?.count ?? 0 }
    var isLoaded: Bool { result != nil }
    var canUndo: Bool { !history.isEmpty }

    private var result: PHFetchResult<PHAsset>? = nil
    private var forDeletionAlbum: PHAssetCollection? = nil
    private var history: [(index: Int, asset: PHAsset, action: SortAction)] = []

    private let targetSize: CGSize
    private let contentMode: PHImageContentMode
    // Where the last session left off, so sorting resumes on the same photo
    private let positionKey = "pinwheel.lastAssetID"

    init(targetSize: CGSize, contentMode: PHImageContentMode) {
        self.targetSize = targetSize
        self.contentMode = contentMode
    }

    private var currentAsset: PHAsset? {
        guard let result, result.count > 0 else { return nil }
        return result.object(at: currentIndex % result.count)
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
        if let id = UserDefaults.standard.string(forKey: positionKey),
           let saved = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject {
            let idx = fetched.index(of: saved)
            if idx != NSNotFound { currentIndex = idx }
        }
        loadCurrentPhoto()
        ensureForDeletionAlbum()
    }

    private func loadCurrentPhoto() {
        currentImage = nil
        currentAlbums = []
        guard let asset = currentAsset else { return }
        let id = asset.localIdentifier
        UserDefaults.standard.set(id, forKey: positionKey)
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
                // Ignore late results for a photo the user already moved past
                guard let image, self.currentAsset?.localIdentifier == id else { return }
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
                guard self.currentAsset?.localIdentifier == id else { return }
                self.currentAlbums = names
            }
        }
    }

    // MARK: ForDeletion album

    private func ensureForDeletionAlbum() {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title = %@", PhotoSorter.forDeletionTitle)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts)
        if let album = existing.firstObject {
            forDeletionAlbum = album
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

    /// Applies `action` to the current photo and moves to the next one.
    func apply(_ action: SortAction) {
        guard let asset = currentAsset else { return }
        perform(action, on: asset, undoing: false)
        history.append((currentIndex, asset, action))
        currentIndex = (currentIndex + 1) % count
        loadCurrentPhoto()
    }

    /// Reverts the most recent action and returns to that photo.
    func undo() {
        guard let last = history.popLast() else { return }
        perform(last.action, on: last.asset, undoing: true)
        currentIndex = last.index
        loadCurrentPhoto()
    }

    private func perform(_ action: SortAction, on asset: PHAsset, undoing: Bool) {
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
        case .skip:
            return
        }
        if case .hide = action {} else if album == nil { return }

        PHPhotoLibrary.shared().performChanges {
            if let album {
                guard let req = PHAssetCollectionChangeRequest(for: album) else { return }
                if undoing { req.removeAssets([asset] as NSArray) }
                else       { req.addAssets([asset] as NSArray) }
            } else {
                PHAssetChangeRequest(for: asset).isHidden = !undoing
            }
        } completionHandler: { success, error in
            guard !success else { return }
            DispatchQueue.main.async {
                self.lastError = error?.localizedDescription ?? "The photo library change failed."
            }
        }
    }

    func clearError() { lastError = nil }
}
