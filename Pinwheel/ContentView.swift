import SwiftUI
import Photos

// MARK: - Direction Model

enum SwipeDirection: String, CaseIterable {
    case north     = "N"
    case northEast = "NE"
    case east      = "E"
    case southEast = "SE"
    case south     = "S"
    case southWest = "SW"
    case west      = "W"
    case northWest = "NW"

    var midAngle: Double {
        switch self {
        case .east:      return 0
        case .southEast: return 45
        case .south:     return 90
        case .southWest: return 135
        case .west:      return 180
        case .northWest: return 225
        case .north:     return 270
        case .northEast: return 315
        }
    }

    var color: Color {
        switch self {
        case .north:     return Color(hex: 0x4A8FD4)
        case .northEast: return Color(hex: 0x45B89E)
        case .east:      return Color(hex: 0x5CBF5C)
        case .southEast: return Color(hex: 0xC9B83A)
        case .south:     return Color(hex: 0xE07840)
        case .southWest: return Color(hex: 0xC83C5A)
        case .west:      return Color(hex: 0x8840C0)
        case .northWest: return Color(hex: 0x4A54C0)
        }
    }

    // Sector boundaries: N=36°, S=40°, E=W=60°, diagonals fill remainder.
    // Screen coords: 0°=East, clockwise.
    var startAngle: Double {
        switch self {
        case .east:      return -30
        case .southEast: return  30
        case .south:     return  70
        case .southWest: return 110
        case .west:      return 150
        case .northWest: return 210
        case .north:     return 252
        case .northEast: return 288
        }
    }

    var endAngle: Double {
        switch self {
        case .east:      return  30
        case .southEast: return  70
        case .south:     return 110
        case .southWest: return 150
        case .west:      return 210
        case .northWest: return 252
        case .north:     return 288
        case .northEast: return 330
        }
    }

    static func from(angleDegrees: Double) -> SwipeDirection {
        let n = ((angleDegrees.truncatingRemainder(dividingBy: 360)) + 360)
            .truncatingRemainder(dividingBy: 360)
        if n >= 330 || n <  30 { return .east }
        if n <  70             { return .southEast }
        if n < 110             { return .south }
        if n < 150             { return .southWest }
        if n < 210             { return .west }
        if n < 252             { return .northWest }
        if n < 288             { return .north }
        return .northEast
    }

    var fullName: String {
        switch self {
        case .north:     return "North"
        case .northEast: return "Northeast"
        case .east:      return "East"
        case .southEast: return "Southeast"
        case .south:     return "South"
        case .southWest: return "Southwest"
        case .west:      return "West"
        case .northWest: return "Northwest"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red:   Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >>  8) & 0xFF) / 255,
            blue:  Double( hex        & 0xFF) / 255
        )
    }
}

// MARK: - Gesture Certainty Tracker

struct GestureCertainty {
    private let fullCertaintyDistance: CGFloat = 120
    private let minDistance: CGFloat = 12

    private(set) var translation: CGSize = .zero

    var distance: CGFloat {
        sqrt(translation.width * translation.width + translation.height * translation.height)
    }

    var certainty: CGFloat {
        min(distance / fullCertaintyDistance, 1.0)
    }

    var angleDegrees: Double {
        (atan2(Double(translation.height), Double(translation.width)) * 180 / .pi + 360)
            .truncatingRemainder(dividingBy: 360)
    }

    var direction: SwipeDirection? {
        distance > minDistance ? SwipeDirection.from(angleDegrees: angleDegrees) : nil
    }

    mutating func update(translation: CGSize) {
        self.translation = translation
    }

    mutating func reset() {
        translation = .zero
    }
}

// MARK: - Photo Card

struct PhotoCardView: View {
    let image: UIImage?
    let offset: CGSize
    let tintColor: Color
    let certainty: CGFloat
    let cardWidth: CGFloat
    let scale: CGFloat
    let scaleAnchor: UnitPoint
    let showBorder: Bool
    let pendingActionLabel: String?
    let pendingActionIcon: String?
    // Temporary: shows which albums this photo is already in.
    // Remove albumNames parameter (and the call-site fetch) when hiding sorted photos is implemented.
    let albumNames: [String]

    private var cardHeight: CGFloat { cardWidth * 1.35 }
    private var rotation: Double { Double(offset.width) / 26.0 }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color(white: 0.18)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 44))
                            .foregroundColor(.white.opacity(0.25))
                    )
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipped()
        .overlay(tintColor.opacity(Double(certainty) * 0.38))
        .overlay(alignment: .bottomLeading) {
            if !albumNames.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(albumNames, id: \.self) { name in
                        Text(name)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                .padding(12)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(tintColor, lineWidth: showBorder ? 3 : 0)
                .animation(.easeOut(duration: 0.12), value: showBorder)
        )
        .overlay {
            if let label = pendingActionLabel {
                VStack(spacing: 6) {
                    if let icon = pendingActionIcon {
                        Image(systemName: icon)
                            .font(.system(size: 26, weight: .semibold))
                    }
                    Text(label)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 14))
                .opacity(min(Double(certainty) * 2.0, 1.0))
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 28, x: 0, y: 14)
        // Scale before offset so the anchor stays pinned to the finger contact point
        .scaleEffect(scale, anchor: scaleAnchor)
        .rotationEffect(.degrees(rotation))
        .offset(offset)
    }
}

// MARK: - Full-Screen Wedge

struct WedgeShape: Shape {
    let center: CGPoint
    let startAngle: Double
    let endAngle: Double
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: center)
        p.addArc(center: center, radius: radius,
                 startAngle: .degrees(startAngle),
                 endAngle:   .degrees(endAngle),
                 clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - App Mode

enum AppMode: String, CaseIterable {
    case assign = "Assign"
    case swipe  = "Swipe"
}

// MARK: - Swipe Action

enum SwipeAction {
    case addToAlbum(PHAssetCollection)
    case delete
    case hide
    case skip

    var label: String {
        switch self {
        case .addToAlbum(let col): return col.localizedTitle ?? "Untitled"
        case .delete:              return "Delete"
        case .hide:                return "Hide"
        case .skip:                return "Do Nothing"
        }
    }

    var icon: String {
        switch self {
        case .addToAlbum: return "photo.stack"
        case .delete:     return "trash"
        case .hide:       return "eye.slash"
        case .skip:       return "forward"
        }
    }
}

// MARK: - Album Picker Sheet

// Smart album subtypes shown under "Regular Albums" (excludes media-type filters and Recents)
private let regularSmartAlbumSubtypes: Set<PHAssetCollectionSubtype> = [
    .smartAlbumUserLibrary,
    .smartAlbumFavorites,
]

struct AlbumPickerView: View {
    let onSelect: (SwipeAction) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var regularAlbums: [PHAssetCollection] = []
    @State private var userAlbums:    [PHAssetCollection] = []
    @State private var sharedAlbums:  [PHAssetCollection] = []
    @State private var hiddenIDs:     Set<String> = []

    @State private var addToAlbumExpanded: Bool = true
    @State private var regularExpanded:    Bool = true
    @State private var albumsExpanded:     Bool = true
    @State private var sharedExpanded:     Bool = true
    @State private var hiddenExpanded:     Bool = false

    private let hiddenKey = "pinwheel.hiddenAlbumIDs"

    private var visibleRegular: [PHAssetCollection] { regularAlbums.filter { !hiddenIDs.contains($0.localIdentifier) } }
    private var visibleUser:    [PHAssetCollection] { userAlbums.filter    { !hiddenIDs.contains($0.localIdentifier) } }
    private var visibleShared:  [PHAssetCollection] { sharedAlbums.filter  { !hiddenIDs.contains($0.localIdentifier) } }
    private var hiddenAlbums:   [PHAssetCollection] { (regularAlbums + userAlbums + sharedAlbums).filter { hiddenIDs.contains($0.localIdentifier) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    quickActionRow(label: "Do Nothing", icon: "forward",   action: .skip)
                    quickActionRow(label: "Delete",     icon: "trash",     action: .delete)
                    quickActionRow(label: "Hide",       icon: "eye.slash", action: .hide)
                }

                DisclosureGroup(isExpanded: $addToAlbumExpanded) {
                    if !visibleRegular.isEmpty {
                        DisclosureGroup(isExpanded: $regularExpanded) {
                            ForEach(visibleRegular, id: \.localIdentifier) { albumRow($0) }
                        } label: {
                            Text("Regular Albums").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if !visibleUser.isEmpty {
                        DisclosureGroup(isExpanded: $albumsExpanded) {
                            ForEach(visibleUser, id: \.localIdentifier) { albumRow($0) }
                        } label: {
                            Text("Albums").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if !visibleShared.isEmpty {
                        DisclosureGroup(isExpanded: $sharedExpanded) {
                            ForEach(visibleShared, id: \.localIdentifier) { albumRow($0) }
                        } label: {
                            Text("Shared Albums").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if visibleRegular.isEmpty && visibleUser.isEmpty && visibleShared.isEmpty {
                        Text("No albums found").foregroundColor(.secondary).font(.subheadline)
                    }
                } label: {
                    Label("Add to Album", systemImage: "photo.stack").font(.headline)
                }

                if !hiddenAlbums.isEmpty {
                    DisclosureGroup(isExpanded: $hiddenExpanded) {
                        ForEach(hiddenAlbums, id: \.localIdentifier) { albumRow($0, isHidden: true) }
                    } label: {
                        Label("Hidden Albums", systemImage: "eye.slash")
                            .font(.subheadline).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Assign Action")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                hiddenIDs = Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
                fetchAndGroup()
            }
        }
    }

    @ViewBuilder
    private func quickActionRow(label: String, icon: String, action: SwipeAction) -> some View {
        Button {
            onSelect(action)
            dismiss()
        } label: {
            Label(label, systemImage: icon).foregroundColor(.primary)
        }
    }

    @ViewBuilder
    private func albumRow(_ album: PHAssetCollection, isHidden: Bool = false) -> some View {
        HStack {
            Button {
                onSelect(.addToAlbum(album))
                dismiss()
            } label: {
                Text(album.localizedTitle ?? "Untitled").foregroundColor(.primary)
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                var ids = hiddenIDs
                if isHidden { ids.remove(album.localIdentifier) }
                else        { ids.insert(album.localIdentifier) }
                hiddenIDs = ids
                UserDefaults.standard.set(Array(ids), forKey: hiddenKey)
            } label: {
                Image(systemName: isHidden ? "eye" : "eye.slash")
                    .foregroundColor(.secondary)
                    .font(.system(size: 15))
            }
            .buttonStyle(.plain)
        }
    }

    private func fetchAndGroup() {
        var smart:  [PHAssetCollection] = []
        var user:   [PHAssetCollection] = []
        var shared: [PHAssetCollection] = []

        PHAssetCollection
            .fetchAssetCollections(with: .smartAlbum, subtype: .any, options: nil)
            .enumerateObjects { col, _, _ in
                guard !(col.localizedTitle ?? "").isEmpty else { return }
                if regularSmartAlbumSubtypes.contains(col.assetCollectionSubtype) { smart.append(col) }
            }

        PHAssetCollection
            .fetchAssetCollections(with: .album, subtype: .any, options: nil)
            .enumerateObjects { col, _, _ in
                let title = col.localizedTitle ?? ""
                guard !title.isEmpty, title != "ForDeletion" else { return }
                if col.assetCollectionSubtype == .albumCloudShared { return }  // handled separately
                user.append(col)
            }

        PHAssetCollection
            .fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil)
            .enumerateObjects { col, _, _ in
                guard !(col.localizedTitle ?? "").isEmpty else { return }
                shared.append(col)
            }

        regularAlbums = smart.sorted  { ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "") }
        userAlbums    = user.sorted   { ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "") }
        sharedAlbums  = shared.sorted { ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "") }
    }
}

// MARK: - Content View

struct ContentView: View {
    // MARK: Mode
    @State private var mode: AppMode = .assign

    // MARK: Assign mode
    @State private var assignments: [SwipeDirection: SwipeAction] = [:]
    @State private var assigningDirection: SwipeDirection? = nil
    @State private var showingAlbumPicker = false
    @State private var showingAuthAlert = false

    // MARK: Swipe mode — gesture
    @State private var tracker = GestureCertainty()
    @State private var isDragging = false
    @State private var activeDirection: SwipeDirection? = nil
    @State private var certainty: CGFloat = 0
    @State private var angleDegrees: Double = 0

    // MARK: Swipe mode — photo card
    @State private var photoResult: PHFetchResult<PHAsset>? = nil
    @State private var currentPhotoIndex: Int = 0
    @State private var forDeletionAlbum: PHAssetCollection? = nil
    @State private var currentImage: UIImage? = nil
    @State private var currentPhotoAlbums: [String] = []
    @State private var cardOffset: CGSize = .zero
    @State private var cardScale: CGFloat = 1.0
    @State private var cardOpacity: Double = 1.0
    @State private var isFlyingOff: Bool = false
    @State private var scaleAnchor: UnitPoint = .center

    // Temporary: remove this line (and the fetchAlbumMemberships call) when hiding sorted photos is implemented
    private let showAlbumMembership = true

    private let baseOpacity: CGFloat = 0.60
    // Certainty threshold at which releasing the finger commits the swipe
    private let commitThreshold: CGFloat = 0.70

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
            let radius = sqrt(pow(geo.size.width, 2) + pow(geo.size.height, 2))

            ZStack {
                // --- Wedges (both modes) ---
                ForEach(SwipeDirection.allCases, id: \.self) { dir in
                    WedgeShape(
                        center:     center,
                        startAngle: dir.startAngle,
                        endAngle:   dir.endAngle,
                        radius:     radius
                    )
                    .fill(wedgeFillColor(for: dir))
                    .opacity(wedgeOpacity(for: dir))
                    .animation(.linear(duration: 0.05), value: certainty)
                    .animation(.easeOut(duration: 0.2), value: activeDirection)
                    .onTapGesture {
                        guard mode == .assign else { return }
                        handleAssignTap(direction: dir)
                    }
                }

                // --- Dividers (at sector boundaries) ---
                // Hidden between adjacent wedges that belong to the same effective group
                let boundaries: [Double] = [30, 70, 110, 150, 210, 252, 288, 330]
                ForEach(0..<8, id: \.self) { i in
                    let eff1 = effectiveDirection(for: ringOrder[i])
                    let eff2 = effectiveDirection(for: ringOrder[(i + 1) % 8])
                    let merged = eff1 != nil && eff1 == eff2
                    if !merged {
                        let rad = boundaries[i] * .pi / 180
                        Path { p in
                            p.move(to: center)
                            p.addLine(to: CGPoint(
                                x: center.x + CGFloat(cos(rad)) * radius,
                                y: center.y + CGFloat(sin(rad)) * radius
                            ))
                        }
                        .stroke(Color.black.opacity(0.18), lineWidth: 1)
                    }
                }

                // --- Wedge labels (both modes; non-interactive in swipe mode) ---
                ForEach(SwipeDirection.allCases, id: \.self) { dir in
                    wedgeLabel(for: dir, center: center)
                }

                // --- Swipe mode: photo card + gesture ---
                if mode == .swipe {
                    PhotoCardView(
                        image:       currentImage,
                        offset:      cardOffset,
                        tintColor:   activeDirection?.color ?? .clear,
                        certainty:   certainty,
                        cardWidth:   geo.size.width * 0.88,
                        scale:       cardScale,
                        scaleAnchor: scaleAnchor,
                        showBorder:         certainty >= commitThreshold && activeDirection != nil,
                        pendingActionLabel: activeDirection.flatMap { assignments[$0] }?.label,
                        pendingActionIcon:  activeDirection.flatMap { assignments[$0] }?.icon,
                        albumNames:         showAlbumMembership ? currentPhotoAlbums : []
                    )
                    .opacity(cardOpacity)
                    .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard !isFlyingOff else { return }
                                    isDragging   = true
                                    cardOffset   = value.translation
                                    tracker.update(translation: value.translation)
                                    certainty    = tracker.certainty
                                    angleDegrees = tracker.angleDegrees
                                    activeDirection = tracker.direction.flatMap { effectiveDirection(for: $0) }

                                    // Compute UnitPoint anchor from where the finger first touched the card
                                    let cardW = geo.size.width * 0.88
                                    let cardH = cardW * 1.35
                                    let ox = value.startLocation.x - (geo.size.width  - cardW) / 2
                                    let oy = value.startLocation.y - (geo.size.height - cardH) / 2
                                    scaleAnchor = UnitPoint(
                                        x: max(0, min(1, ox / cardW)),
                                        y: max(0, min(1, oy / cardH))
                                    )

                                    updateCardScale(certainty: tracker.certainty)
                                }
                                .onEnded { _ in
                                    isDragging = false
                                    let snap         = tracker.translation
                                    let snapCertainty = tracker.certainty
                                    tracker.reset()

                                    if snapCertainty >= commitThreshold {
                                        commitSwipe(translation: snap)
                                    } else {
                                        // Not committed — spring card back to center
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) {
                                            cardOffset  = .zero
                                            cardScale   = 1.0
                                        }
                                        withAnimation(.easeOut(duration: 0.3)) {
                                            certainty       = 0
                                            activeDirection = nil
                                        }
                                        scaleAnchor = .center
                                    }
                                }
                        )
                }

                // --- Chrome overlay ---
                VStack {
                    modeToggle
                        .padding(.top, 56)
                    Spacer()
                    if mode == .swipe {
                        swipeHUD
                            .padding(.bottom, 48)
                    }
                }
                .padding(.horizontal, 24)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showingAlbumPicker) {
            AlbumPickerView { action in
                if let dir = assigningDirection {
                    assignments[dir] = action
                }
                assigningDirection = nil
            }
        }
        .alert("Photo Library Access Required", isPresented: $showingAuthAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please allow Pinwheel to access your photo library in Settings.")
        }
        .onAppear {
            if mode == .swipe { initializePhotosIfNeeded() }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .swipe { initializePhotosIfNeeded() }
        }
    }

    // MARK: - Direction merging helpers

    // Clockwise ring order by midAngle (east=0° through northEast=315°)
    private let ringOrder: [SwipeDirection] = [
        .east, .southEast, .south, .southWest, .west, .northWest, .north, .northEast
    ]

    // Returns the nearest assigned direction for `dir`, walking the ring both ways.
    // Returns nil only when nothing at all is assigned.
    private func effectiveDirection(for dir: SwipeDirection) -> SwipeDirection? {
        if assignments[dir] != nil { return dir }
        guard let idx = ringOrder.firstIndex(of: dir) else { return nil }
        let n = ringOrder.count
        var cw: (dir: SwipeDirection, dist: Int)?
        var ccw: (dir: SwipeDirection, dist: Int)?
        for step in 1..<n {
            if cw == nil {
                let c = ringOrder[(idx + step) % n]
                if assignments[c] != nil { cw = (c, step) }
            }
            if ccw == nil {
                let c = ringOrder[(idx - step + n) % n]
                if assignments[c] != nil { ccw = (c, step) }
            }
            if cw != nil && ccw != nil { break }
        }
        switch (cw, ccw) {
        case (.none, .none):             return nil
        case (.some(let a), .none):      return a.dir
        case (.none, .some(let b)):      return b.dir
        case (.some(let a), .some(let b)): return b.dist < a.dist ? b.dir : a.dir
        }
    }

    private func wedgeFillColor(for dir: SwipeDirection) -> Color {
        effectiveDirection(for: dir)?.color ?? dir.color
    }

    // MARK: - Wedge opacity

    private func wedgeOpacity(for dir: SwipeDirection) -> CGFloat {
        switch mode {
        case .assign:
            return 0.72
        case .swipe:
            guard let active = activeDirection else { return baseOpacity }
            // Highlight all wedges that belong to the same effective group
            return effectiveDirection(for: dir) == active
                ? baseOpacity + (1.0 - baseOpacity) * certainty
                : baseOpacity * (1.0 - 0.65 * certainty)
        }
    }

    // MARK: - Assign mode label

    private func wedgeLabel(for dir: SwipeDirection, center: CGPoint) -> some View {
        let rad = dir.midAngle * .pi / 180
        let dist: CGFloat = 150
        let x = center.x + CGFloat(cos(rad)) * dist
        let y = center.y + CGFloat(sin(rad)) * dist
        let action = assignments[dir]

        return VStack(spacing: 5) {
            if let action {
                Image(systemName: action.icon)
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.85))
                Text(action.label)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 110)
            } else {
                Image(systemName: "plus.circle")
                    .font(.system(size: 22))
                    .foregroundColor(.white.opacity(0.55))
            }
            Text(dir.rawValue)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.65))
                .tracking(1)
        }
        .position(x: x, y: y)
        .allowsHitTesting(false)
    }

    // MARK: - Album assignment

    private func handleAssignTap(direction: SwipeDirection) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .authorized, .limited:
            assigningDirection = direction
            showingAlbumPicker = true
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                DispatchQueue.main.async {
                    if newStatus == .authorized || newStatus == .limited {
                        assigningDirection = direction
                        showingAlbumPicker = true
                    } else {
                        showingAuthAlert = true
                    }
                }
            }
        default:
            showingAuthAlert = true
        }
    }

    // MARK: - Photo management

    private func initializePhotosIfNeeded() {
        guard photoResult == nil else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .authorized, .limited:
            fetchPhotos()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
                DispatchQueue.main.async {
                    if s == .authorized || s == .limited { fetchPhotos() }
                }
            }
        default:
            break
        }
    }

    private func fetchPhotos() {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: opts)
        photoResult = result
        currentPhotoIndex = 0
        loadCurrentPhoto()
        ensureForDeletionAlbum()
    }

    private func loadCurrentPhoto() {
        guard let result = photoResult, result.count > 0 else { return }
        let asset = result.object(at: currentPhotoIndex % result.count)
        if showAlbumMembership { fetchAlbumMemberships(for: asset) }
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .opportunistic
        opts.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 700, height: 945),
            contentMode: .aspectFill,
            options: opts
        ) { image, _ in
            DispatchQueue.main.async {
                if let image { currentImage = image }
            }
        }
    }

    private func advancePhoto() {
        guard let result = photoResult, result.count > 0 else { return }
        currentPhotoIndex = (currentPhotoIndex + 1) % result.count
        currentImage = nil
        currentPhotoAlbums = []
        loadCurrentPhoto()
    }

    private func fetchAlbumMemberships(for asset: PHAsset) {
        DispatchQueue.global(qos: .userInitiated).async {
            var names: [String] = []
            PHAssetCollection
                .fetchAssetCollectionsContaining(asset, with: .album, options: nil)
                .enumerateObjects { col, _, _ in
                    let title = col.localizedTitle ?? ""
                    if !title.isEmpty, title != "ForDeletion" { names.append(title) }
                }
            PHAssetCollection
                .fetchAssetCollectionsContaining(asset, with: .smartAlbum, options: nil)
                .enumerateObjects { col, _, _ in
                    if regularSmartAlbumSubtypes.contains(col.assetCollectionSubtype),
                       let title = col.localizedTitle { names.append(title) }
                }
            DispatchQueue.main.async { currentPhotoAlbums = names }
        }
    }

    // MARK: - ForDeletion album

    private func ensureForDeletionAlbum() {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title = %@", "ForDeletion")
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts)
        if let album = existing.firstObject {
            forDeletionAlbum = album
            return
        }
        PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "ForDeletion")
        } completionHandler: { success, _ in
            guard success else { return }
            let created = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts)
            DispatchQueue.main.async { forDeletionAlbum = created.firstObject }
        }
    }

    private func applyAction(_ action: SwipeAction) {
        guard let result = photoResult, result.count > 0 else { return }
        let asset = result.object(at: currentPhotoIndex % result.count)
        switch action {
        case .addToAlbum(let album):
            PHPhotoLibrary.shared().performChanges {
                guard let req = PHAssetCollectionChangeRequest(for: album) else { return }
                req.addAssets([asset] as NSArray)
            }
        case .delete:
            guard let album = forDeletionAlbum else { return }
            PHPhotoLibrary.shared().performChanges {
                guard let req = PHAssetCollectionChangeRequest(for: album) else { return }
                req.addAssets([asset] as NSArray)
            }
        case .hide:
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).isHidden = true
            }
        case .skip:
            break
        }
    }

    // MARK: - Card scale

    private func updateCardScale(certainty: CGFloat) {
        // Linear 1.0 → 0.50 over full certainty range
        cardScale = 1.0 - 0.50 * certainty
    }

    // MARK: - Commit swipe

    private func commitSwipe(translation: CGSize) {
        isFlyingOff = true
        let committedDirection = activeDirection  // capture before animation clears it
        let dist = max(sqrt(translation.width * translation.width +
                            translation.height * translation.height), 1)
        let flyTarget = CGSize(
            width:  translation.width  / dist * 1000,
            height: translation.height / dist * 1000
        )

        withAnimation(.easeIn(duration: 0.26)) {
            cardOffset  = flyTarget
            cardOpacity = 0
        } completion: {
            // Apply action before advancing so currentPhotoIndex is still valid
            if let dir = committedDirection, let action = assignments[dir] {
                applyAction(action)
            }
            advancePhoto()
            cardOffset  = .zero
            cardScale   = 1.0
            scaleAnchor = .center
            withAnimation(.easeOut(duration: 0.22)) {
                cardOpacity = 1
            } completion: {
                isFlyingOff = false
            }
        }

        withAnimation(.easeOut(duration: 0.2)) {
            certainty       = 0
            activeDirection = nil
        }
    }

    // MARK: - Mode toggle

    private var modeToggle: some View {
        HStack(spacing: 2) {
            ForEach(AppMode.allCases, id: \.self) { m in
                Button(m.rawValue) {
                    withAnimation(.easeOut(duration: 0.2)) { mode = m }
                }
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundColor(mode == m ? .white : Color.white.opacity(0.5))
                .padding(.vertical, 8)
                .padding(.horizontal, 22)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(mode == m ? Color.white.opacity(0.22) : Color.clear)
                )
                .animation(.easeOut(duration: 0.15), value: mode)
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Swipe HUD

    @ViewBuilder
    private var swipeHUD: some View {
        if let dir = activeDirection {
            HStack(spacing: 16) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                    .rotationEffect(.degrees(angleDegrees - 90))
                    .animation(.easeOut(duration: 0.08), value: angleDegrees)

                VStack(alignment: .leading, spacing: 1) {
                    Text(dir.fullName)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    HStack(spacing: 8) {
                        Text(String(format: "%.1f°", angleDegrees))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.6))
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.15))
                                Capsule()
                                    .fill(dir.color)
                                    .frame(width: g.size.width * certainty)
                                    .animation(.linear(duration: 0.05), value: certainty)
                            }
                        }
                        .frame(width: 60, height: 6)
                    }
                }

                Spacer()

                RoundedRectangle(cornerRadius: 8)
                    .fill(dir.color)
                    .frame(width: 36, height: 36)
                    .overlay(
                        Text(dir.rawValue)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .opacity(Double(0.4 + 0.6 * certainty))
                    .animation(.linear(duration: 0.05), value: certainty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            Text(isDragging ? "Keep swiping…" : "Swipe anywhere")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.7))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.opacity)
        }
    }
}

#Preview {
    ContentView()
}
