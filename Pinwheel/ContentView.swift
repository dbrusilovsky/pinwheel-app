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
    let image: PlatformImage?
    let offset: CGSize
    let tintColor: Color
    let certainty: CGFloat
    let cardSize: CGSize
    let scale: CGFloat
    let scaleAnchor: UnitPoint
    let showBorder: Bool
    let pendingActionLabel: String?
    let pendingActionIcon: String?
    // Temporary: shows which albums this photo is already in.
    // Remove albumNames parameter (and the call-site fetch) when hiding sorted photos is implemented.
    let albumNames: [String]
    /// The cluster's other photos, fanned out behind the card
    var stack: [PHAsset] = []
    /// How many photos the card stands for (shown when more than one)
    var clusterCount: Int = 1
    /// Explains what a cluster card is; shown when one first appears
    var showClusterHint: Bool = false
    /// Pinch-zoom applied to the photo inside the card
    var zoom = PhotoZoom()

    private var rotation: Double { Double(offset.width) / 26.0 }

    var body: some View {
        Group {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .scaleEffect(zoom.scale)
                    .offset(zoom.pan)
            } else {
                Color(white: 0.18)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 44))
                            .foregroundColor(.white.opacity(0.25))
                    )
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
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
        .overlay(alignment: .topTrailing) { clusterBadge }
        .overlay { clusterHint }
        .background { stackBehind }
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

    @ViewBuilder
    private var clusterHint: some View {
        if showClusterHint, clusterCount > 1 {
            VStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 28, weight: .semibold))
                Text("\(clusterCount) similar photos")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                VStack(alignment: .leading, spacing: 6) {
                    #if os(macOS)
                    hintRow("arrow.up.and.down.and.arrow.left.and.right", "Drag or press a key to sort them all")
                    hintRow("cursorarrow.click", "Click or press ↩ to go through them")
                    #else
                    hintRow("hand.draw", "Swipe to sort them all")
                    hintRow("hand.tap", "Tap to go through them")
                    #endif
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 16))
            .padding(16)
            // Gets out of the way as soon as the card moves
            .opacity(1 - min(Double(certainty) * 4, 1))
            .transition(.opacity)
        }
    }

    private func hintRow(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 13, weight: .medium, design: .rounded))
    }

    @ViewBuilder
    private var clusterBadge: some View {
        if clusterCount > 1 {
            Label("\(clusterCount)", systemImage: "square.stack.fill")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.black.opacity(0.5), in: Capsule())
                .padding(12)
        }
    }

    // Up to two of the cluster's other photos peek out from behind
    private var stackBehind: some View {
        ForEach(Array(stack.prefix(2).enumerated()), id: \.element.localIdentifier) { i, asset in
            StackedPhoto(asset: asset, size: cardSize)
                .rotationEffect(.degrees(i == 0 ? 5 : -4))
                .offset(x: i == 0 ? 14 : -12, y: i == 0 ? -10 : 8)
                .zIndex(Double(-i))
        }
    }
}

/// A cluster photo peeking out from behind the card.
private struct StackedPhoto: View {
    let asset: PHAsset
    let size: CGSize
    @State private var image: PlatformImage? = nil

    var body: some View {
        ZStack {
            Color(white: 0.22)
            if let image {
                Image(platformImage: image).resizable().scaledToFill()
            }
            Color.black.opacity(0.25)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .task(id: asset.localIdentifier) {
            image = await PhotoThumbnails.load(asset, side: max(size.width, size.height))
        }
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

// MARK: - Platform Layout

/// Sizes and system hooks that differ between the iPhone and a Mac window.
enum PlatformLayout {
    #if os(macOS)
    static let photoTargetSize = CGSize(width: 2000, height: 2000)
    static let topInset: CGFloat = 16
    static let bottomInset: CGFloat = 20
    static let idleHint = "Drag the photo or press a key"

    // Leave room around the card for the wedge labels and the controls
    static func cardBox(in size: CGSize) -> CGSize {
        CGSize(width:  min(size.width * 0.7, size.width - 300),
               height: min(size.height * 0.55, size.height - 300))
    }

    // Labels sit out toward the window's edge along their wedge's ray, inset
    // enough to stay inside the window and clear of the top controls and
    // bottom HUD. They don't move with the photo.
    static func labelDistance(in size: CGSize, angle: Double) -> CGFloat {
        rayExit(halfSize: CGSize(width: size.width / 2 - 70, height: size.height / 2 - 110), angle: angle)
    }

    /// Distance from the center of a rectangle to its edge along `angle` (degrees).
    private static func rayExit(halfSize: CGSize, angle: Double) -> CGFloat {
        let rad = angle * .pi / 180
        let dx = abs(cos(rad)), dy = abs(sin(rad))
        let tx = dx > 0.0001 ? halfSize.width  / dx : .infinity
        let ty = dy > 0.0001 ? halfSize.height / dy : .infinity
        return min(tx, ty)
    }

    static func openPhotoSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }
    #else
    static let photoTargetSize = CGSize(width: 1200, height: 1200)
    static let topInset: CGFloat = 56
    static let bottomInset: CGFloat = 48
    static let idleHint = "Swipe anywhere"

    // The original portrait card is now the largest a photo can grow to
    static func cardBox(in size: CGSize) -> CGSize {
        CGSize(width: size.width * 0.88, height: size.width * 0.88 * 1.35)
    }

    // Labels stay at a fixed radius; the card covers them while sorting
    static func labelDistance(in size: CGSize, angle: Double) -> CGFloat { 150 }

    static func openPhotoSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
    #endif
}

extension PlatformLayout {
    /// The largest card with the photo's own proportions that fits the box,
    /// so nothing gets cropped.
    static func cardSize(in size: CGSize, aspect: CGFloat) -> CGSize {
        fit(aspect: aspect, in: cardBox(in: size))
    }

    /// The largest size with the given proportions that fits in `box`.
    static func fit(aspect: CGFloat, in box: CGSize) -> CGSize {
        guard aspect > 0 else { return box }
        return aspect > box.width / box.height
            ? CGSize(width: box.width, height: box.width / aspect)
            : CGSize(width: box.height * aspect, height: box.height)
    }
}

// MARK: - App Mode

enum AppMode: String, CaseIterable {
    case assign = "Assign"
    case swipe  = "Swipe"
    case bursts = "Bursts"
}

// MARK: - Content View

struct ContentView: View {
    // MARK: Mode
    @State private var mode: AppMode = .assign

    // MARK: Assign mode
    @State private var config = ConfigStore(storageKey: "pinwheel.swipeConfig")
    @State private var assigningDirection: SwipeDirection? = nil
    @State private var showingAlbumPicker = false
    /// A swipe landed on "Pick Action"; holds the swipe so the card can fly off the same way
    @State private var pickingTranslation: CGSize? = nil
    @State private var showingAuthAlert = false
    /// Photos in ForDeletion when the user asked to empty it
    @State private var confirmingEmpty: Int? = nil
    @State private var emptiedMessage: String? = nil

    // MARK: Swipe mode — gesture
    @State private var tracker = GestureCertainty()
    @State private var isDragging = false
    @State private var activeDirection: SwipeDirection? = nil
    @State private var certainty: CGFloat = 0
    @State private var angleDegrees: Double = 0

    // MARK: Swipe mode — photo card
    @State private var sorter = PhotoSorter(targetSize: PlatformLayout.photoTargetSize, contentMode: .aspectFit)
    @State private var cardOffset: CGSize = .zero
    @State private var cardScale: CGFloat = 1.0
    @State private var cardOpacity: Double = 1.0
    @State private var isFlyingOff: Bool = false
    @State private var scaleAnchor: UnitPoint = .center

    // MARK: Swipe mode — zoom
    @State private var zoom = PhotoZoom()
    /// Zoom when the current pinch began
    @State private var zoomAtPinchStart: PhotoZoom? = nil
    /// Pan when the current drag began, while zoomed
    @State private var panAtDragStart: CGSize? = nil
    /// A pinch happened during this touch, so its drag must not sort
    @State private var pinchedThisTouch = false
    @State private var dragInProgress = false
    /// The card's size, for zooming from the keyboard
    @State private var zoomFrame: CGSize = .zero

    // MARK: Bursts tab (experimental)
    @State private var burstLab = BurstLab()
    /// Keep/discard marks for the current cluster, kept if the carousel is closed early
    @State private var review: ClusterReview? = nil
    @State private var showingReview = false
    /// The cluster whose instructions are showing over its card
    @State private var hintedCluster: [String]? = nil

    #if os(macOS)
    // MARK: Keyboard (macOS)
    @State private var keyMap = KeyMap()
    @State private var keyEditingDirection: SwipeDirection? = nil
    #endif

    // Temporary: remove this line when hiding sorted photos is implemented
    private let showAlbumMembership = true

    // Wedges are drawn opaque at rest; only wedges outside the active group dim while dragging
    private let baseOpacity: CGFloat = 1.0
    // Certainty threshold at which releasing the finger commits the swipe
    private let commitThreshold: CGFloat = 0.70

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
            let radius = sqrt(pow(geo.size.width, 2) + pow(geo.size.height, 2))
            let cardSize = PlatformLayout.cardSize(in: geo.size, aspect: sorter.currentAspect)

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
                    #if os(macOS)
                    .contextMenu {
                        Button("Set Action…") { handleAssignTap(direction: dir) }
                        Button(keyMap.key(for: dir) == nil ? "Set Key…" : "Change Key…") {
                            keyEditingDirection = dir
                        }
                        if assignment(for: dir) != nil {
                            Button("Clear Action") { config.set(nil, for: dir.rawValue) }
                        }
                    }
                    #endif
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
                    wedgeLabel(for: dir, center: center,
                               distance: PlatformLayout.labelDistance(in: geo.size, angle: dir.midAngle))
                }

                // --- Swipe mode: photo card + gesture ---
                if mode == .swipe {
                    PhotoCardView(
                        image:       sorter.currentImage,
                        offset:      cardOffset,
                        tintColor:   activeDirection?.color ?? .clear,
                        certainty:   certainty,
                        cardSize:    cardSize,
                        scale:       cardScale,
                        scaleAnchor: scaleAnchor,
                        showBorder:         certainty >= commitThreshold && activeDirection != nil,
                        pendingActionLabel: activeDirection.flatMap { assignment(for: $0) }?.label,
                        pendingActionIcon:  activeDirection.flatMap { assignment(for: $0) }?.icon,
                        albumNames:         showAlbumMembership ? sorter.currentAlbums : [],
                        stack:              sorter.showsCluster ? (sorter.cluster?.remaining.dropLast().reversed() ?? []) : [],
                        clusterCount:       sorter.showsCluster ? sorter.cluster?.remaining.count ?? 1 : 1,
                        showClusterHint:    hintedCluster != nil && hintedCluster == clusterKey && !zoom.isZoomed,
                        zoom:               zoom
                    )
                    .opacity(cardOpacity)
                    .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard !isFlyingOff else { return }
                                    dragInProgress = true
                                    // Two fingers are zooming, not sorting
                                    if pinchedThisTouch { return }
                                    // Zoomed in, a drag looks around the photo instead of sorting it
                                    if zoom.isZoomed {
                                        let start = panAtDragStart ?? zoom.pan
                                        panAtDragStart = start
                                        zoom.setPan(CGSize(width: start.width + value.translation.width,
                                                           height: start.height + value.translation.height),
                                                    in: cardSize)
                                        return
                                    }
                                    isDragging   = true
                                    cardOffset   = value.translation
                                    tracker.update(translation: value.translation)
                                    certainty    = tracker.certainty
                                    angleDegrees = tracker.angleDegrees
                                    activeDirection = tracker.direction.flatMap { effectiveDirection(for: $0) }

                                    // Compute UnitPoint anchor from where the finger first touched the card
                                    let cardW = cardSize.width
                                    let cardH = cardSize.height
                                    let ox = value.startLocation.x - (geo.size.width  - cardW) / 2
                                    let oy = value.startLocation.y - (geo.size.height - cardH) / 2
                                    scaleAnchor = UnitPoint(
                                        x: max(0, min(1, ox / cardW)),
                                        y: max(0, min(1, oy / cardH))
                                    )

                                    updateCardScale(certainty: tracker.certainty)
                                }
                                .onEnded { _ in
                                    dragInProgress = false
                                    if pinchedThisTouch || panAtDragStart != nil || zoom.isZoomed {
                                        pinchedThisTouch = false
                                        panAtDragStart = nil
                                        tracker.reset()
                                        return
                                    }
                                    isDragging = false
                                    let snap         = tracker.translation
                                    let snapCertainty = tracker.certainty
                                    let wasTap = tracker.distance < 6
                                    tracker.reset()

                                    if wasTap, sorter.showsCluster, !isFlyingOff, !zoom.isZoomed {
                                        cardOffset = .zero
                                        cardScale = 1.0
                                        scaleAnchor = .center
                                        openReview()
                                    } else if snapCertainty >= commitThreshold {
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
                        .simultaneousGesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    guard !isFlyingOff else { return }
                                    if zoomAtPinchStart == nil {
                                        zoomAtPinchStart = zoom
                                        pinchedThisTouch = dragInProgress
                                        cancelSortingDrag()
                                    }
                                    guard let start = zoomAtPinchStart else { return }
                                    // Where the pinch began, from the card's center (the card sits at the window's center)
                                    let point = CGPoint(x: value.startLocation.x - center.x,
                                                        y: value.startLocation.y - center.y)
                                    var next = start
                                    next.setScale(start.scale * value.magnification, around: point, in: cardSize)
                                    zoom = next
                                }
                                .onEnded { _ in
                                    zoomAtPinchStart = nil
                                    if !dragInProgress { pinchedThisTouch = false }
                                    // Nearly back to normal size snaps all the way back
                                    if zoom.scale < 1.08 { resetZoom() }
                                }
                        )
                        .simultaneousGesture(
                            TapGesture(count: 2).onEnded { if zoom.isZoomed { resetZoom() } }
                        )
                        .onChange(of: cardSize, initial: true) { _, size in zoomFrame = size }
                }

                // --- Bursts tab: covers the pinwheel with the Burst Lab ---
                if mode == .bursts {
                    Color(white: 0.08)
                    BurstLabView(lab: burstLab)
                        .padding(.top, PlatformLayout.topInset + 64)
                }

                #if os(macOS)
                // The title bar is hidden, so give the window a strip to drag it by
                Color.clear
                    .frame(height: 28)
                    .contentShape(Rectangle())
                    .gesture(WindowDragGesture())
                    .frame(maxHeight: .infinity, alignment: .top)
                #endif

                // --- Chrome overlay ---
                VStack {
                    HStack(spacing: 10) {
                        modeToggle
                        if mode == .assign { setupMenu }
                        #if os(macOS)
                        if mode == .swipe { undoButton; redoButton }
                        #endif
                        if mode == .swipe { emptyForDeletionButton }
                    }
                    .padding(.top, PlatformLayout.topInset)
                    Spacer()
                    if mode == .swipe {
                        swipeHUD
                            .padding(.bottom, PlatformLayout.bottomInset)
                    }
                    #if os(macOS)
                    if mode == .assign {
                        Text("Click a wedge or press its key to set an action · right-click to change the key")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 28)
                    }
                    #endif
                }
                .padding(.horizontal, 24)

                // --- Cluster review carousel ---
                if mode == .swipe, showingReview, let review {
                    ClusterReviewView(review: review, onFinish: finishReview, onClose: closeReview)
                        .zIndex(10)
                }
            }
        }
        // Ignore the safe area on the GeometryReader itself so geo.size matches the
        // space the ZStack draws into; otherwise the hub sits off-center
        .ignoresSafeArea()
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 640)
        // Listen at the window, not through focus: clicking a button can
        // take focus away from the pinwheel and silence the keys
        .onWindowKeyDown { event in
            handleKey(characters: event.charactersIgnoringModifiers ?? "",
                      key: PressedKey(keyCode: event.keyCode),
                      modifiers: event.modifierFlags)
        }
        .sheet(item: $keyEditingDirection) { dir in
            KeyCaptureSheet(
                direction:  dir,
                currentKey: keyMap.key(for: dir),
                onCapture:  { keyMap.set($0, for: dir) },
                onClear:    { keyMap.clear(dir) }
            )
        }
        #endif
        .sheet(isPresented: $showingAlbumPicker) {
            AlbumPickerView { action in
                if let dir = assigningDirection {
                    config.set(action, for: dir.rawValue)
                }
                assigningDirection = nil
            }
        }
        .sheet(isPresented: Binding(
            get: { pickingTranslation != nil },
            set: { if !$0 { pickingTranslation = nil } }
        )) {
            AlbumPickerView(title: sorter.showsCluster ? "Sort These Photos" : "Sort This Photo", offersPick: false) { action in
                let translation = pickingTranslation ?? CGSize(width: 0, height: 200)
                pickingTranslation = nil
                // Let the sheet start closing before the card flies off
                DispatchQueue.main.async { commitSwipe(translation: translation, action: action) }
            }
        }
        .alert(
            confirmingEmpty == 0 ? "\(PhotoSorter.forDeletionTitle) Is Empty" : "Delete \(confirmingEmpty ?? 0) Photos?",
            isPresented: Binding(get: { confirmingEmpty != nil }, set: { if !$0 { confirmingEmpty = nil } })
        ) {
            if confirmingEmpty == 0 {
                Button("OK", role: .cancel) {}
            } else {
                Button("Delete", role: .destructive) {
                    sorter.emptyForDeletion { deleted in
                        if deleted > 0 { emptiedMessage = "Deleted \(deleted) photos. They're in Recently Deleted for 30 days if you change your mind." }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            if confirmingEmpty == 0 {
                Text("Nothing has been sorted into \(PhotoSorter.forDeletionTitle) yet.")
            } else {
                Text("Everything in \(PhotoSorter.forDeletionTitle) will be deleted from your library and moved to Recently Deleted, where you can recover it for about 30 days. It can't be undone here.")
            }
        }
        .alert("Photos Deleted", isPresented: Binding(get: { emptiedMessage != nil }, set: { if !$0 { emptiedMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(emptiedMessage ?? "")
        }
        .alert("Photo Library Access Required", isPresented: $showingAuthAlert) {
            Button("Open Settings") { PlatformLayout.openPhotoSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please allow Pinwheel to access your photo library in Settings.")
        }
        .alert("Couldn't Sort Photo", isPresented: Binding(
            get: { sorter.lastError != nil },
            set: { if !$0 { sorter.clearError() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sorter.lastError ?? "")
        }
        .onAppear {
            if mode == .swipe { initializePhotosIfNeeded() }
            // Get the Burst Lab's list ready before anyone opens the tab
            burstLab.scanIfAuthorized()
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .swipe { initializePhotosIfNeeded() }
        }
        // Each photo starts unzoomed; zooming in fetches a sharper copy
        .onChange(of: sorter.displayID) { zoom = PhotoZoom() }
        .onChange(of: zoom.isZoomed) { _, zoomed in
            if zoomed { sorter.loadDetail() }
        }
        // A scan (or a change in the Bursts tab) may have found the current photo's group
        .onChange(of: burstLab.groupsVersion) {
            if !showingReview { sorter.refreshCluster() }
        }
        // Explain each new cluster over its card for a few seconds
        .onChange(of: clusterKey) { _, key in
            withAnimation(.easeOut(duration: 0.25)) { hintedCluster = key }
            guard let key else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard hintedCluster == key else { return }
                withAnimation(.easeOut(duration: 0.4)) { hintedCluster = nil }
            }
        }
    }

    // MARK: - Direction merging helpers

    // Clockwise ring order by midAngle (east=0° through northEast=315°)
    private let ringOrder: [SwipeDirection] = [
        .east, .southEast, .south, .southWest, .west, .northWest, .north, .northEast
    ]

    private func assignment(for dir: SwipeDirection) -> SortAction? {
        config.bindings[dir.rawValue]
    }

    // Returns the nearest assigned direction for `dir`, walking the ring both ways.
    // Returns nil only when nothing at all is assigned.
    private func effectiveDirection(for dir: SwipeDirection) -> SwipeDirection? {
        if assignment(for: dir) != nil { return dir }
        guard let idx = ringOrder.firstIndex(of: dir) else { return nil }
        let n = ringOrder.count
        var cw: (dir: SwipeDirection, dist: Int)?
        var ccw: (dir: SwipeDirection, dist: Int)?
        for step in 1..<n {
            if cw == nil {
                let c = ringOrder[(idx + step) % n]
                if assignment(for: c) != nil { cw = (c, step) }
            }
            if ccw == nil {
                let c = ringOrder[(idx - step + n) % n]
                if assignment(for: c) != nil { ccw = (c, step) }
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
        case .assign, .bursts:
            return baseOpacity
        case .swipe:
            guard let active = activeDirection else { return baseOpacity }
            // Highlight all wedges that belong to the same effective group
            return effectiveDirection(for: dir) == active
                ? baseOpacity + (1.0 - baseOpacity) * certainty
                : baseOpacity * (1.0 - 0.65 * certainty)
        }
    }

    // MARK: - Assign mode label

    private func wedgeLabel(for dir: SwipeDirection, center: CGPoint, distance dist: CGFloat) -> some View {
        let rad = dir.midAngle * .pi / 180
        let x = center.x + CGFloat(cos(rad)) * dist
        let y = center.y + CGFloat(sin(rad)) * dist
        let action = assignment(for: dir)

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
            #if os(macOS)
            if let key = keyMap.key(for: dir) { KeyCap(label: key) }
            #endif
        }
        .position(x: x, y: y)
        .allowsHitTesting(false)
    }

    // MARK: - Album assignment

    private func handleAssignTap(direction: SwipeDirection) {
        PhotoSorter.requestAccess { granted in
            if granted {
                assigningDirection = direction
                showingAlbumPicker = true
            } else {
                showingAuthAlert = true
            }
        }
    }

    // MARK: - Photo management

    private func initializePhotosIfNeeded() {
        PhotoSorter.requestAccess { granted in
            guard granted else { return }
            if sorter.groupLookup == nil {
                sorter.groupLookup = { [burstLab] in burstLab.group(containing: $0) }
            }
            sorter.loadIfNeeded()
            burstLab.scanIfAuthorized()
        }
    }

    // MARK: - Zoom

    private func resetZoom() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { zoom = PhotoZoom() }
    }

    /// Drops a sort that a pinch interrupted, springing the card back.
    private func cancelSortingDrag() {
        tracker.reset()
        isDragging = false
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            cardOffset = .zero
            cardScale  = 1.0
            certainty  = 0
            activeDirection = nil
        }
        scaleAnchor = .center
    }

    /// Zooms the card or the carousel photo by `factor` around its center (⌘+ / ⌘−).
    private func zoomBy(_ factor: CGFloat) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            if showingReview, let review {
                review.zoom(by: factor)
            } else {
                zoom.setScale(zoom.scale * factor, in: zoomFrame)
            }
        }
    }

    // MARK: - Cluster review

    /// Identifies the cluster on the card, if the card is showing one
    private var clusterKey: [String]? {
        guard sorter.showsCluster, let remaining = sorter.cluster?.remaining else { return nil }
        return remaining.map(\.localIdentifier)
    }

    private func openReview() {
        hintedCluster = nil
        guard let remaining = sorter.cluster?.remaining, remaining.count >= 2 else { return }
        // Reopening the same cluster picks up where the user left off
        if review?.assets.map(\.localIdentifier) != remaining.map(\.localIdentifier) {
            review = ClusterReview(assets: remaining)
        }
        withAnimation(.easeOut(duration: 0.2)) { showingReview = true }
    }

    private func closeReview() {
        withAnimation(.easeOut(duration: 0.2)) { showingReview = false }
    }

    private func finishReview() {
        guard let review else { return }
        withAnimation(.easeOut(duration: 0.2)) { showingReview = false }
        sorter.discard(review.discarded)
        self.review = nil
    }

    #if os(macOS)
    // MARK: - Keyboard (macOS)

    /// Returns true when the press was used.
    private func handleKey(characters: String, key: PressedKey, modifiers: NSEvent.ModifierFlags) -> Bool {
        // ⌘+ / ⌘− / ⌘0 zoom the photo
        if modifiers.contains(.command), mode == .swipe, !modifiers.contains(.control) {
            switch characters {
            case "=", "+": zoomBy(1.5); return true
            case "-":      zoomBy(1 / 1.5); return true
            case "0":
                if showingReview { review?.resetZoom() } else { resetZoom() }
                return true
            default: break
            }
        }
        // Leave other ⌘/⌃/⌥ shortcuts to the menus and buttons
        guard modifiers.isDisjoint(with: [.command, .control, .option]) else { return false }
        guard mode != .bursts else { return false }
        let dir = keyMap.direction(for: characters.lowercased())

        if mode == .assign {
            guard let dir else { return false }
            handleAssignTap(direction: dir)
            return true
        }

        if showingReview, let review {
            let browse = Animation.spring(response: 0.35, dampingFraction: 0.85)
            switch key {
            case .up:           withAnimation(browse) { review.move(by: -1) }
            case .down:         withAnimation(browse) { review.move(by: 1) }
            case .left, .delete: review.commit(.discard, onComplete: finishReview)
            case .right:        review.commit(.keep, onComplete: finishReview)
            case .escape:
                if review.zoom.isZoomed { review.resetZoom() } else { closeReview() }
            default:            break
            }
            return true
        }

        // Swallow presses while a card is moving so they don't stack up
        guard !isFlyingOff, !isDragging else { return true }

        switch key {
        case .escape where zoom.isZoomed:
            resetZoom()
            return true
        case .enter where sorter.showsCluster:
            openReview()
            return true
        case .space, .right:
            guard sorter.count > 0 else { return false }
            // No active direction, so commitSwipe applies .skip
            commitSwipe(translation: CGSize(width: 200, height: 0))
            return true
        case .left:
            undoSort()
            return true
        case .delete:
            guard sorter.count > 0 else { return false }
            // Straight to ForDeletion, whatever the wedges say; the card drops away
            commitSwipe(translation: CGSize(width: 0, height: 200), action: .delete)
            return true
        default:
            break
        }

        guard let dir else { return false }
        // Unlike a drag, a key never borrows a neighbor's action: an empty
        // wedge's key opens that wedge's picker instead
        guard assignment(for: dir) != nil else {
            handleAssignTap(direction: dir)
            return true
        }
        guard sorter.count > 0 else { return false }

        // Light up the wedge as if the card had been dragged there
        let rad = dir.midAngle * .pi / 180
        activeDirection = dir
        certainty       = 1
        angleDegrees    = dir.midAngle
        commitSwipe(translation: CGSize(width: cos(rad) * 200, height: sin(rad) * 200))
        return true
    }

    private func undoSort() {
        guard sorter.canUndo, !isFlyingOff, !showingReview else { return }
        sorter.undo()
    }

    private func redoSort() {
        guard sorter.canRedo, !isFlyingOff, !showingReview else { return }
        sorter.redo()
    }
    #endif

    // MARK: - Card scale

    private func updateCardScale(certainty: CGFloat) {
        // Linear 1.0 → 0.50 over full certainty range
        cardScale = 1.0 - 0.50 * certainty
    }

    // MARK: - Commit swipe

    /// Flies the card off along `translation` and applies the active
    /// direction's action, or `action` when given (as for the Delete key).
    private func commitSwipe(translation: CGSize, action: SortAction? = nil) {
        let committedAction = action ?? activeDirection.flatMap { assignment(for: $0) } ?? .skip  // capture before animation clears it
        if committedAction == .pick {
            // Hold the card in place and ask which action to take
            withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) {
                cardOffset = .zero
                cardScale  = 1.0
            }
            withAnimation(.easeOut(duration: 0.2)) {
                certainty       = 0
                activeDirection = nil
            }
            scaleAnchor = .center
            pickingTranslation = translation
            return
        }
        isFlyingOff = true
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
            // apply() also advances to the next photo
            sorter.apply(committedAction)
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
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { mode = m }
                } label: {
                    Text(m.rawValue)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(mode == m ? .white : Color.white.opacity(0.5))
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(mode == m ? Color.white.opacity(0.22) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                #if os(macOS)
                .buttonStyle(.plain)
                #endif
                .animation(.easeOut(duration: 0.15), value: mode)
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func chromeIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
    }

    #if os(macOS)
    private var undoButton: some View {
        Button { undoSort() } label: {
            chromeIcon("arrow.uturn.backward")
        }
        .buttonStyle(.plain)
        .keyboardShortcut("z", modifiers: .command)
        .disabled(!sorter.canUndo)
        .opacity(sorter.canUndo ? 1 : 0.45)
        .help("Undo the last sort (⌘Z or ←)")
    }

    private var redoButton: some View {
        Button { redoSort() } label: {
            chromeIcon("arrow.uturn.forward")
        }
        .buttonStyle(.plain)
        .keyboardShortcut("z", modifiers: [.command, .shift])
        .disabled(!sorter.canRedo)
        .opacity(sorter.canRedo ? 1 : 0.45)
        .help("Redo (⇧⌘Z)")
    }
    #endif

    // MARK: - Emptying ForDeletion

    private var emptyForDeletionButton: some View {
        Button {
            sorter.refreshForDeletionCount()
            confirmingEmpty = sorter.forDeletionCount
        } label: {
            chromeIcon("trash.slash")
                .overlay(alignment: .topTrailing) {
                    // How many photos are waiting to be deleted
                    if sorter.forDeletionCount > 0 {
                        Text("\(sorter.forDeletionCount)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Color.red, in: Capsule())
                            .offset(x: 6, y: -6)
                    }
                }
        }
        #if os(macOS)
        .buttonStyle(.plain)
        .help("Delete the \(sorter.forDeletionCount) photos in \(PhotoSorter.forDeletionTitle) at once (one confirmation)…")
        #endif
    }

    // MARK: - Saved setups

    private var setupMenu: some View {
        Menu {
            Button("New Setup", systemImage: "plus") {
                config.switchTo(nil)
            }
            .disabled(config.bindings.isEmpty)
            if !config.recent.isEmpty {
                Section("Recent Setups") {
                    ForEach(config.recent) { saved in
                        Button(saved.summary) { config.switchTo(saved) }
                    }
                }
            }
        } label: {
            chromeIcon("clock.arrow.circlepath")
        }
        #if os(macOS)
        // Otherwise macOS draws a full-width pop-up button that shoves the toggle aside
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Start a new setup or switch back to an earlier one")
        #endif
    }

    // MARK: - Swipe HUD

    private var idleHint: String {
        guard sorter.showsCluster, let n = sorter.cluster?.remaining.count else { return PlatformLayout.idleHint }
        #if os(macOS)
        return "\(n) similar photos · drag to sort them all, or click or press ↩ to go through them"
        #else
        return "\(n) similar photos · swipe to sort them all, or tap to go through them"
        #endif
    }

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
                    Text(assignment(for: dir)?.label ?? "Do Nothing")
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
                        Image(systemName: assignment(for: dir)?.icon ?? "forward")
                            .font(.system(size: 14, weight: .bold))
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
            Text(isDragging ? "Keep swiping…" : idleHint)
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
