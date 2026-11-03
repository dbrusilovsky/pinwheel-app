import Foundation
import Photos
import Vision
import ImageIO
import Observation

// MARK: - Models

/// A proposed burst: consecutive photos taken close together that look alike.
struct BurstCandidate: Identifiable {
    let id: String
    /// Where the proposed set sits in the lab's time-ordered library
    let range: Range<Int>
    let assets: [PHAsset]
    /// Largest feature-print distance between neighbors in the set
    let maxDistance: Double

    var start: Date? { assets.first?.creationDate }
    var span: TimeInterval {
        guard let first = assets.first?.creationDate, let last = assets.last?.creationDate else { return 0 }
        return last.timeIntervalSince(first)
    }
}

/// What happened at each step of turning a set into a burst.
struct BurstReport {
    let burstID: String
    var exported = 0
    /// Files whose rewritten metadata reads back with our burst ID
    var idWritten = 0
    /// Files that already carried an Apple maker note (iPhone photos)
    var hadAppleMakerNote = 0
    var makerNoteKeys: [String] = []
    /// Files rewritten without re-encoding (metadata-only copy)
    var lossless = 0
    /// Files with HDR gain maps / depth / portrait data, and how many copies kept them
    var hadAuxiliaryData = 0
    var keptAuxiliaryData = 0
    var auxiliaryKinds: Set<String> = []
    /// Originals carrying Photos edits
    var edited = 0
    /// How edits were carried to the copies: kept revertible, or baked into the image
    var editsMode: EditsMode? = nil
    /// Imported copies that Photos reports as edited (checked after import)
    var copiesWithEdits = 0
    /// Edited versions that Photos rendered without an HDR gain map
    var editsWithoutHDR = 0

    enum EditsMode: String {
        case revertible = "revertible"
        case baked = "baked in"
    }
    var importedIDs: [String] = []
    /// Of the imported copies, how many Photos reports as part of a burst
    var recognized = 0
    var photosBurstIDs: [String] = []
    var notes: [String] = []
    var originalsMoved = false
    var copiesDeleted = false

    var editsCarried: Bool { copiesWithEdits == edited }

    var worked: Bool {
        !importedIDs.isEmpty && recognized == importedIDs.count && photosBurstIDs.count == 1
    }
}

struct BurstTrial: Identifiable {
    enum Status {
        case working(String)
        case done(BurstReport)
        case failed(String)
    }

    let id: String
    let assets: [PHAsset]
    var status: Status
}

enum BurstLabError: LocalizedError {
    case noOriginal
    case unreadable(String)
    case unwritable(String)

    var errorDescription: String? {
        switch self {
        case .noOriginal:          return "Couldn't find an original photo file to export."
        case .unreadable(let f):   return "Couldn't read \(f) as an image."
        case .unwritable(let f):   return "Couldn't write a rewritten copy of \(f)."
        }
    }
}

// MARK: - Burst Lab

/// Experimental: finds photos that look like an unmarked burst and tries to
/// turn a set into a real Photos burst by re-importing copies that share an
/// Apple maker-note burst ID (the trick from bensmithett.com's article,
/// done with ImageIO instead of exiftool).
@Observable
final class BurstLab {
    static let albumTitle = "Pinwheel Burst Tests"

    // MARK: Settings

    var maxGap: TimeInterval = 60
    /// Neighbors further apart than this (feature-print distance) split a set
    var threshold: Double = 0.6 { didSet { groupsVersion += 1 } }

    /// Bumped whenever the proposed groups may have changed, so the sorting
    /// view knows to look up the current photo's group again
    private(set) var groupsVersion = 0

    // MARK: Scan state

    private(set) var isScanning = false
    private(set) var hasScanned = false
    private(set) var photosChecked = 0
    private(set) var photosToCheck = 0
    private(set) var scanError: String? = nil

    /// Every scanned photo, oldest first (no real bursts or screenshots)
    private(set) var library: [PHAsset] = []
    /// Runs of `library` taken within `maxGap` of each other, newest first
    private var clusters: [Range<Int>] = []
    /// Neighbor distances for each scanned cluster; filled in as the scan runs
    /// Keyed by cluster number, since the scan starts wherever sorting left off
    private var clusterDistances: [Int: [Double?]] = [:] { didSet { groupsVersion += 1 } }
    /// Where each photo sits in `library`, and which cluster it falls in
    private var libraryIndex: [String: Int] = [:]
    private var clusterOf: [Int: Int] = [:]
    private var featurePrints: [String: FeaturePrintObservation] = [:]
    private var scanTask: Task<Void, Never>? = nil

    // MARK: Review state

    private(set) var trials: [BurstTrial] = []
    /// How the user has grown, shrunk or thinned each candidate
    private var windows: [String: BatchWindow] = [:] { didSet { groupsVersion += 1 } }
    /// Candidates the user split, mapped to the two halves that replace them
    private var splitParts: [String: [BurstCandidate]] = [:] { didSet { groupsVersion += 1 } }
    /// Feature-print distance between library[i] and library[i + 1], where known
    private var neighborDistances: [Int: Double] = [:]
    private var dismissed: Set<String> { didSet { groupsVersion += 1 } }
    private var triedAssetIDs: Set<String> = [] { didSet { groupsVersion += 1 } }

    private let dismissedKey = "pinwheel.burstLab.dismissed"

    init() {
        dismissed = Set(UserDefaults.standard.stringArray(forKey: dismissedKey) ?? [])
    }

    var candidates: [BurstCandidate] {
        clusters.indices.filter { clusterDistances[$0] != nil }.flatMap(candidates(inCluster:))
    }

    /// The candidates found in one scanned cluster
    private func candidates(inCluster k: Int) -> [BurstCandidate] {
        let cluster = clusters[k]
        guard let distances = clusterDistances[k] else { return [] }
        let proposed = BurstGrouping.similarRuns(distances: distances, threshold: threshold)
            .filter { $0.count >= 2 }
            .map { makeCandidate((cluster.lowerBound + $0.lowerBound)..<(cluster.lowerBound + $0.upperBound)) }
        // Split candidates are replaced, in place, by their halves (which may be split again)
        func expand(_ candidate: BurstCandidate) -> [BurstCandidate] {
            splitParts[candidate.id].map { $0.flatMap(expand) } ?? [candidate]
        }
        return proposed.flatMap(expand).filter { candidate in
            !dismissed.contains(candidate.id)
                && !candidate.assets.contains { triedAssetIDs.contains($0.localIdentifier) }
        }
    }

    /// The selected photos of the proposed burst that `asset` belongs to,
    /// oldest first, or nil if it isn't part of one (or hasn't been scanned).
    func group(containing asset: PHAsset) -> [PHAsset]? {
        guard let index = libraryIndex[asset.localIdentifier], let k = clusterOf[index] else { return nil }
        // A batch the user grew can reach into the clusters on either side
        for nearby in [k, k - 1, k + 1] where clusterDistances[nearby] != nil {
            for candidate in candidates(inCluster: nearby) {
                let included = window(for: candidate).included
                if included.count >= 2, included.contains(index) { return included.map { library[$0] } }
            }
        }
        return nil
    }

    private func makeCandidate(_ range: Range<Int>) -> BurstCandidate {
        let assets = Array(library[range])
        let id = "\(assets[0].localIdentifier)…\(assets[assets.count - 1].localIdentifier)"
        let maxDistance = range.dropLast().compactMap { neighborDistances[$0] }.max() ?? 0
        return BurstCandidate(id: id, range: range, assets: assets, maxDistance: maxDistance)
    }

    // MARK: Scanning

    func scan() {
        scanTask?.cancel()
        // Low priority so a background scan doesn't slow down sorting
        scanTask = Task(priority: .utility) { await runScan() }
    }

    /// Starts a scan if one hasn't run yet, without ever prompting for access.
    func scanIfAuthorized() {
        guard !hasScanned, !isScanning else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return }
        scan()
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    private func runScan() async {
        isScanning = true
        scanError = nil
        defer { isScanning = false; hasScanned = true }

        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let fetched = PHAsset.fetchAssets(with: .image, options: opts)

        // Real bursts are already grouped, and screenshots taken together aren't bursts
        var assets: [PHAsset] = []
        var dates: [Date] = []
        fetched.enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate,
                  asset.burstIdentifier == nil,
                  !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            assets.append(asset)
            dates.append(date)
        }

        // Newest first, so recent sets show up while older ones are still scanning
        library = assets
        windows = [:]
        splitParts = [:]
        neighborDistances = [:]
        clusters = BurstGrouping.timeClusters(dates: dates, maxGap: maxGap)
            .filter { $0.count >= 2 }
            .reversed()
        libraryIndex = Dictionary(uniqueKeysWithValues: assets.enumerated().map { ($1.localIdentifier, $0) })
        clusterOf = [:]
        for (k, range) in clusters.enumerated() {
            for index in range { clusterOf[index] = k }
        }
        clusterDistances = [:]
        photosChecked = 0
        photosToCheck = clusters.reduce(0) { $0 + $1.count }

        for k in scanOrder() {
            let range = clusters[k]
            if Task.isCancelled { return }
            let cluster = Array(library[range])
            var distances: [Double?] = []
            var previous = await featurePrint(for: cluster[0])
            photosChecked += 1
            for asset in cluster.dropFirst() {
                if Task.isCancelled { return }
                let current = await featurePrint(for: asset)
                if let previous, let current {
                    distances.append(try? previous.distance(to: current))
                } else {
                    distances.append(nil)
                }
                previous = current
                photosChecked += 1
            }
            for (offset, distance) in distances.enumerated() {
                if let distance { neighborDistances[range.lowerBound + offset] = distance }
            }
            clusterDistances[k] = distances
        }
    }

    /// Cluster numbers in the order to scan them: from where sorting left off
    /// back through older photos (the way sorting goes), then the newer ones.
    private func scanOrder() -> [Int] {
        guard let id = UserDefaults.standard.string(forKey: PhotoSorter.positionKey),
              let resumeDate = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject?.creationDate,
              let start = clusters.firstIndex(where: { (library[$0.lowerBound].creationDate ?? .distantPast) <= resumeDate })
        else { return Array(clusters.indices) }
        return Array(start..<clusters.count) + Array(0..<start)
    }

    private func featurePrint(for asset: PHAsset) async -> FeaturePrintObservation? {
        if let cached = featurePrints[asset.localIdentifier] { return cached }
        guard let image = await PhotoThumbnails.load(asset, side: 360)?.cgImageValue else { return nil }
        let observation = try? await GenerateImageFeaturePrintRequest().perform(on: image)
        featurePrints[asset.localIdentifier] = observation
        return observation
    }

    // MARK: Reviewing

    func window(for candidate: BurstCandidate) -> BatchWindow {
        windows[candidate.id] ?? BatchWindow(range: candidate.range, libraryCount: library.count)
    }

    /// Selects or deselects a photo, or adds a neighbor to the batch.
    func tap(_ index: Int, in candidate: BurstCandidate) {
        var window = window(for: candidate)
        window.tap(index)
        windows[candidate.id] = window
    }

    /// Replaces `candidate` with two candidates, cut just before library[index].
    func split(_ candidate: BurstCandidate, before index: Int) {
        guard let (left, right) = window(for: candidate).split(before: index) else { return }
        let parts = [makeCandidate(left.range), makeCandidate(right.range)]
        windows[parts[0].id] = left
        windows[parts[1].id] = right
        splitParts[candidate.id] = parts
    }

    func selectedAssets(in candidate: BurstCandidate) -> [PHAsset] {
        window(for: candidate).included.map { library[$0] }
    }

    func dismiss(_ candidate: BurstCandidate) {
        dismissed.insert(candidate.id)
        UserDefaults.standard.set(Array(dismissed), forKey: dismissedKey)
    }

    // MARK: Burstifying

    func burstify(_ candidate: BurstCandidate) {
        let assets = selectedAssets(in: candidate)
        guard assets.count >= 2 else { return }
        triedAssetIDs.formUnion(assets.map(\.localIdentifier))
        trials.insert(BurstTrial(id: UUID().uuidString, assets: assets, status: .working("Starting…")), at: 0)
        let trialID = trials[0].id
        Task { await runBurstify(trialID: trialID, assets: assets) }
    }

    private func update(_ trialID: String, _ status: BurstTrial.Status) {
        guard let i = trials.firstIndex(where: { $0.id == trialID }) else { return }
        trials[i].status = status
    }

    private func runBurstify(trialID: String, assets: [PHAsset]) async {
        let burstID = UUID().uuidString
        var report = BurstReport(burstID: burstID)
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "burstify/\(burstID)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            // 1. Export each photo's files and stamp them with the shared burst ID.
            //    Edited photos also bring their edit instructions and edited render.
            var items: [ImportItem] = []
            for (i, asset) in assets.enumerated() {
                update(trialID, .working("Exporting and rewriting \(i + 1) of \(assets.count)…"))
                let resources = PHAssetResource.assetResources(for: asset)
                guard let photo = resources.first(where: { $0.type == .photo }) else {
                    report.notes.append("Skipped a photo with no original file.")
                    continue
                }
                let original = dir.appending(path: "original-\(i)-\(photo.originalFilename)")
                try await PhotoThumbnails.writeOriginal(photo, to: original)
                report.exported += 1

                let copy = dir.appending(path: "\(i)-\(photo.originalFilename)")
                let result = try BurstMetadata.rewrite(original, to: copy, burstID: burstID)
                if result.hadAppleMakerNote { report.hadAppleMakerNote += 1 }
                if result.idReadsBack { report.idWritten += 1 }
                if result.lossless { report.lossless += 1 }
                if !result.auxiliaryBefore.isEmpty {
                    report.hadAuxiliaryData += 1
                    report.auxiliaryKinds.formUnion(result.auxiliaryBefore)
                    if result.auxiliaryAfter == result.auxiliaryBefore { report.keptAuxiliaryData += 1 }
                }
                if report.makerNoteKeys.isEmpty { report.makerNoteKeys = result.makerNoteKeys }
                var item = ImportItem(asset: asset, filename: photo.originalFilename, photo: copy)

                if let render = resources.first(where: { $0.type == .fullSizePhoto }) {
                    report.edited += 1
                    let renderOriginal = dir.appending(path: "render-original-\(i)-\(render.originalFilename)")
                    try await PhotoThumbnails.writeOriginal(render, to: renderOriginal)
                    // Older renders have no maker note; borrow the original's so the ID has its usual context
                    let renderCopy = dir.appending(path: "render-\(i)-\(render.originalFilename)")
                    let renderResult = try BurstMetadata.rewrite(renderOriginal, to: renderCopy, burstID: burstID,
                                                                 fallbackMakerNote: result.makerNote)
                    if BurstMetadata.hasGainMap(result.auxiliaryBefore),
                       !BurstMetadata.hasGainMap(renderResult.auxiliaryAfter) {
                        report.editsWithoutHDR += 1
                    }
                    item.render = renderCopy

                    if let adjustment = resources.first(where: { $0.type == .adjustmentData }) {
                        let adjustmentURL = dir.appending(path: "adjustment-\(i).plist")
                        try await PhotoThumbnails.writeOriginal(adjustment, to: adjustmentURL)
                        item.adjustment = adjustmentURL
                    }
                }
                items.append(item)
            }
            if report.hadAppleMakerNote < report.exported {
                report.notes.append("\(report.exported - report.hadAppleMakerNote) photo(s) had no Apple maker note; one was created from scratch.")
            }
            if report.editsWithoutHDR > 0 {
                report.notes.append("\(report.editsWithoutHDR) edited version(s) were saved by Photos without HDR data, so they'll look flatter than the unedited original. That's how Photos stored the edit, not something the copy lost.")
            }

            // 2. Import the copies as new photos, keeping each one's date and location.
            //    Try to keep edits revertible; if Photos refuses, bake them in.
            update(trialID, .working("Importing \(items.count) copies into Photos…"))
            let hasEdits = items.contains { $0.render != nil }
            do {
                report.importedIDs = try await importCopies(items, keepEditsRevertible: true)
                if hasEdits { report.editsMode = .revertible }
            } catch where hasEdits {
                report.notes.append("Photos wouldn't accept the edits as revertible (\(error.localizedDescription)), so the edited versions were imported with edits baked in.")
                report.importedIDs = try await importCopies(items, keepEditsRevertible: false)
                report.editsMode = .baked
            }

            // 3. Ask Photos whether it treats the copies as one burst
            check(&report)
            update(trialID, .done(report))
        } catch {
            update(trialID, .failed(error.localizedDescription))
        }
    }

    /// The files for one copy. `render` and `adjustment` are set for edited photos.
    private struct ImportItem {
        let asset: PHAsset
        let filename: String
        let photo: URL
        var render: URL? = nil
        var adjustment: URL? = nil
    }

    /// With `keepEditsRevertible`, an edited photo is imported the way Photos
    /// stores one (original + edit instructions + render), so the copy can
    /// still be reverted. Otherwise its render becomes the copy's original.
    private func importCopies(_ items: [ImportItem], keepEditsRevertible: Bool) async throws -> [String] {
        let album = Self.fetchAlbum(titled: Self.albumTitle)
        let created = IdentifierBox()
        try await PHPhotoLibrary.shared().performChanges {
            var placeholders: [PHObjectPlaceholder] = []
            for item in items {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = item.filename
                if let render = item.render, keepEditsRevertible, let adjustment = item.adjustment {
                    request.addResource(with: .photo, fileURL: item.photo, options: options)
                    request.addResource(with: .adjustmentData, fileURL: adjustment, options: nil)
                    request.addResource(with: .fullSizePhoto, fileURL: render, options: nil)
                } else {
                    request.addResource(with: .photo, fileURL: item.render ?? item.photo, options: options)
                }
                let asset = item.asset
                request.creationDate = asset.creationDate
                request.location = asset.location
                if let placeholder = request.placeholderForCreatedAsset { placeholders.append(placeholder) }
            }
            created.ids = placeholders.map(\.localIdentifier)
            if let album, let albumRequest = PHAssetCollectionChangeRequest(for: album) {
                albumRequest.addAssets(placeholders as NSArray)
            } else {
                PHAssetCollectionChangeRequest
                    .creationRequestForAssetCollection(withTitle: Self.albumTitle)
                    .addAssets(placeholders as NSArray)
            }
        }
        return created.ids
    }

    private func check(_ report: inout BurstReport) {
        let opts = PHFetchOptions()
        opts.includeAllBurstAssets = true
        var recognized = 0
        var withEdits = 0
        var burstIDs = Set<String>()
        PHAsset.fetchAssets(withLocalIdentifiers: report.importedIDs, options: opts).enumerateObjects { asset, _, _ in
            if let id = asset.burstIdentifier {
                recognized += 1
                burstIDs.insert(id)
            }
            if PHAssetResource.assetResources(for: asset).contains(where: { $0.type == .adjustmentData }) {
                withEdits += 1
            }
        }
        report.recognized = recognized
        // Baked-in edits leave no edit record, so count those from what was sent
        report.copiesWithEdits = report.editsMode == .baked ? report.edited : withEdits
        report.photosBurstIDs = burstIDs.sorted()
    }

    /// Re-asks Photos about a finished trial, in case it groups the copies later.
    func recheck(_ trial: BurstTrial) {
        guard case .done(var report) = trial.status else { return }
        check(&report)
        update(trial.id, .done(report))
    }

    // MARK: Cleanup

    /// Moves the original photos into the ForDeletion album, like the Delete action.
    func moveOriginalsToForDeletion(_ trial: BurstTrial) {
        guard case .done(var report) = trial.status else { return }
        Task {
            do {
                let album = Self.fetchAlbum(titled: PhotoSorter.forDeletionTitle)
                let assets = trial.assets
                try await PHPhotoLibrary.shared().performChanges {
                    if let album, let request = PHAssetCollectionChangeRequest(for: album) {
                        request.addAssets(assets as NSArray)
                    } else {
                        PHAssetCollectionChangeRequest
                            .creationRequestForAssetCollection(withTitle: PhotoSorter.forDeletionTitle)
                            .addAssets(assets as NSArray)
                    }
                }
                report.originalsMoved = true
                update(trial.id, .done(report))
            } catch {
                report.notes.append("Moving originals failed: \(error.localizedDescription)")
                update(trial.id, .done(report))
            }
        }
    }

    /// Deletes the imported test copies (Photos asks the user to confirm).
    func deleteCopies(_ trial: BurstTrial) {
        guard case .done(var report) = trial.status else { return }
        let ids = report.importedIDs
        Task {
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let opts = PHFetchOptions()
                    opts.includeAllBurstAssets = true
                    PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: opts))
                }
                report.copiesDeleted = true
                update(trial.id, .done(report))
            } catch {
                report.notes.append("Deleting copies failed: \(error.localizedDescription)")
                update(trial.id, .done(report))
            }
        }
    }

    private static func fetchAlbum(titled title: String) -> PHAssetCollection? {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title = %@", title)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts).firstObject
    }
}

/// Carries placeholder IDs out of a performChanges block.
private final class IdentifierBox: @unchecked Sendable {
    var ids: [String] = []
}

// MARK: - Burst Metadata

nonisolated enum BurstMetadata {
    /// Apple's maker-note key for the burst UUID that Photos groups by
    static let burstKey = "11"

    /// Auxiliary images an iPhone photo can carry alongside the main image.
    /// Dropping the gain maps makes HDR photos look dim on HDR screens.
    static let auxiliaryTypes: [(name: String, type: CFString)] = [
        ("HDR gain map",     kCGImageAuxiliaryDataTypeHDRGainMap),
        ("ISO gain map",     kCGImageAuxiliaryDataTypeISOGainMap),
        ("depth",            kCGImageAuxiliaryDataTypeDepth),
        ("disparity",        kCGImageAuxiliaryDataTypeDisparity),
        ("portrait matte",   kCGImageAuxiliaryDataTypePortraitEffectsMatte),
        ("skin matte",       kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte),
        ("hair matte",       kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte),
        ("teeth matte",      kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte),
        ("glasses matte",    kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte),
        ("sky matte",        kCGImageAuxiliaryDataTypeSemanticSegmentationSkyMatte),
    ]

    struct Result {
        var hadAppleMakerNote: Bool
        var idReadsBack: Bool
        var makerNoteKeys: [String]
        /// The source's Apple maker note, for reuse on a related file
        var makerNote: [AnyHashable: Any]
        /// True if the copy was written without re-encoding the image
        var lossless: Bool
        var auxiliaryBefore: Set<String>
        var auxiliaryAfter: Set<String>
    }

    /// Copies the image at `source` to `destination` with `burstID` stored
    /// under the Apple maker note's burst key, then reads it back to check.
    ///
    /// It first tries a metadata-only copy, which keeps the image bytes and
    /// everything attached to them. ImageIO's metadata API can't express maker
    /// notes, so when the ID doesn't read back, it re-encodes the image and
    /// copies the auxiliary images (gain maps, depth, mattes) across by hand.
    static func rewrite(_ source: URL, to destination: URL, burstID: String,
                        fallbackMakerNote: [AnyHashable: Any] = [:]) throws -> Result {
        guard let image = CGImageSourceCreateWithURL(source as CFURL, nil),
              let type = CGImageSourceGetType(image) else {
            throw BurstLabError.unreadable(source.lastPathComponent)
        }
        let properties = (CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any]) ?? [:]
        let makerNote = (properties[kCGImagePropertyMakerAppleDictionary] as? [AnyHashable: Any]) ?? [:]
        let keys = makerNote.keys.map { "\($0)" }.sorted { (Int($0) ?? .max, $0) < (Int($1) ?? .max, $1) }
        let before = auxiliaryKinds(in: image)

        var lossless = false
        if writeLossless(image, type: type, to: destination, burstID: burstID),
           readBurstID(at: destination) == burstID {
            lossless = true
        } else {
            try writeReencoded(image, type: type, properties: properties,
                               makerNote: makerNote.isEmpty ? fallbackMakerNote : makerNote,
                               to: destination, burstID: burstID)
        }

        let after = CGImageSourceCreateWithURL(destination as CFURL, nil).map(auxiliaryKinds) ?? []
        return Result(hadAppleMakerNote: !makerNote.isEmpty,
                      idReadsBack: readBurstID(at: destination) == burstID,
                      makerNoteKeys: keys,
                      makerNote: makerNote,
                      lossless: lossless,
                      auxiliaryBefore: before,
                      auxiliaryAfter: after)
    }

    private static func writeLossless(_ image: CGImageSource, type: CFString, to destination: URL, burstID: String) -> Bool {
        guard let original = CGImageSourceCopyMetadataAtIndex(image, 0, nil),
              let metadata = CGImageMetadataCreateMutableCopy(original),
              CGImageMetadataSetValueMatchingImageProperty(
                  metadata, kCGImagePropertyMakerAppleDictionary, burstKey as CFString, burstID as CFString),
              let output = CGImageDestinationCreateWithURL(destination as CFURL, type, 1, nil) else {
            return false
        }
        let options = [kCGImageDestinationMetadata: metadata,
                       kCGImageDestinationMergeMetadata: true] as CFDictionary
        return CGImageDestinationCopyImageSource(output, image, options, nil)
    }

    private static func writeReencoded(_ image: CGImageSource, type: CFString, properties: [CFString: Any],
                                       makerNote: [AnyHashable: Any], to destination: URL, burstID: String) throws {
        var properties = properties
        var makerNote = makerNote
        makerNote[burstKey] = burstID
        properties[kCGImagePropertyMakerAppleDictionary] = makerNote
        properties[kCGImageDestinationLossyCompressionQuality] = 0.95

        guard let output = CGImageDestinationCreateWithURL(destination as CFURL, type, 1, nil) else {
            throw BurstLabError.unwritable(destination.lastPathComponent)
        }
        CGImageDestinationAddImageFromSource(output, image, 0, properties as CFDictionary)
        for aux in auxiliaryTypes {
            if let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(image, 0, aux.type) {
                CGImageDestinationAddAuxiliaryDataInfo(output, aux.type, info)
            }
        }
        guard CGImageDestinationFinalize(output) else {
            throw BurstLabError.unwritable(destination.lastPathComponent)
        }
    }

    static func hasGainMap(_ kinds: Set<String>) -> Bool {
        kinds.contains("HDR gain map") || kinds.contains("ISO gain map")
    }

    static func auxiliaryKinds(in image: CGImageSource) -> Set<String> {
        Set(auxiliaryTypes.filter { CGImageSourceCopyAuxiliaryDataInfoAtIndex(image, 0, $0.type) != nil }.map(\.name))
    }

    static func readBurstID(at url: URL) -> String? {
        let properties = CGImageSourceCreateWithURL(url as CFURL, nil)
            .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        let makerNote = properties?[kCGImagePropertyMakerAppleDictionary] as? [AnyHashable: Any]
        return makerNote?[burstKey] as? String
    }
}

// MARK: - Photo loading helpers

enum PhotoThumbnails {
    /// One high-quality thumbnail no larger than `side` points on its long edge.
    static func load(_ asset: PHAsset, side: CGFloat) async -> PlatformImage? {
        await withCheckedContinuation { continuation in
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat  // exactly one callback
            opts.resizeMode = .fast
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: side, height: side),
                contentMode: .aspectFit,
                options: opts
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// Writes a photo's original file to disk, downloading from iCloud if needed.
    static func writeOriginal(_ resource: PHAssetResource, to url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let opts = PHAssetResourceRequestOptions()
            opts.isNetworkAccessAllowed = true
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: opts) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }
}
