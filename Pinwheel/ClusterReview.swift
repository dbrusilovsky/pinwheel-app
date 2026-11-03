import SwiftUI
import Photos
import Observation

// MARK: - Review Model

/// Keep-or-discard marks for the photos in a cluster, plus which one the
/// carousel is showing. Kept separate from the view so the Mac's key handler
/// can drive it too.
@Observable
final class ClusterReview {
    enum Mark { case keep, discard }

    let assets: [PHAsset]
    private(set) var marks: [String: Mark] = [:]
    private(set) var index = 0 {
        // Every photo starts unzoomed
        didSet { if index != oldValue { zoom = PhotoZoom() } }
    }
    /// Pinch-zoom on the photo being shown
    var zoom = PhotoZoom()
    /// The shown photo's on-screen size, for zooming from the keyboard
    var zoomFrame: CGSize = .zero
    /// The photo flying off toward a band after being marked
    private(set) var flying: (id: String, mark: Mark)? = nil

    init(assets: [PHAsset]) {
        self.assets = assets
    }

    var current: PHAsset { assets[index] }
    var markedCount: Int { marks.count }
    var isComplete: Bool { marks.count == assets.count }
    var discarded: [PHAsset] { assets.filter { marks[$0.localIdentifier] == .discard } }

    func mark(of asset: PHAsset) -> Mark? { marks[asset.localIdentifier] }

    /// Marks the photo on screen and moves to the next one still unmarked.
    func mark(_ mark: Mark) {
        marks[current.localIdentifier] = mark
        guard !isComplete else { return }
        let order = Array(index + 1..<assets.count) + Array(0..<index)
        if let next = order.first(where: { marks[assets[$0].localIdentifier] == nil }) { index = next }
    }

    /// Marks every unmarked photo as kept.
    func keepRest() {
        for asset in assets where marks[asset.localIdentifier] == nil { marks[asset.localIdentifier] = .keep }
    }

    /// Flies the current photo toward its band, then records the mark.
    /// `onComplete` runs once every photo has one.
    func commit(_ mark: Mark, onComplete: @escaping () -> Void) {
        guard flying == nil else { return }
        withAnimation(.easeIn(duration: 0.18)) {
            flying = (current.localIdentifier, mark)
        } completion: {
            self.flying = nil
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { self.mark(mark) }
            if self.isComplete {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onComplete() }
            }
        }
    }

    func move(by step: Int) { show(index + step) }

    func zoom(by factor: CGFloat) { zoom.setScale(zoom.scale * factor, in: zoomFrame) }

    func resetZoom() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { zoom = PhotoZoom() }
    }

    func show(_ i: Int) { index = min(max(i, 0), assets.count - 1) }
}

// MARK: - Review Carousel

/// Overlay for going through a cluster one photo at a time: swipe
/// up and down to browse, right to keep, left to discard.
struct ClusterReviewView: View {
    let review: ClusterReview
    let onFinish: () -> Void
    let onClose: () -> Void

    @State private var drag: CGSize = .zero
    @State private var axis: Axis? = nil
    @State private var zoomAtPinchStart: PhotoZoom? = nil
    @State private var panAtDragStart: CGSize? = nil
    @State private var pinchedThisTouch = false
    @State private var dragInProgress = false

    // How far a sideways drag must go to count as a mark
    private let markDistance: CGFloat = 120

    private var sidewaysPull: CGFloat { axis == .horizontal ? drag.width : 0 }
    /// -1 (all the way to Discard, left) … 1 (all the way to Keep, right)
    private var pull: CGFloat { max(-1, min(1, sidewaysPull / markDistance)) }

    var body: some View {
        GeometryReader { geo in
            let photoBox = CGSize(width: geo.size.width * 0.6, height: geo.size.height * 0.5)

            ZStack {
                Rectangle()
                    .fill(.black.opacity(0.72))
                    .background(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .onTapGesture { }  // don't let taps reach the pinwheel

                let shown = PlatformLayout.fit(aspect: aspect(of: review.current), in: photoBox)
                carousel(box: photoBox, height: geo.size.height)
                    .gesture(dragGesture(frame: shown))
                    .simultaneousGesture(pinchGesture(frame: shown, center: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)))
                    .simultaneousGesture(
                        TapGesture(count: 2).onEnded { if review.zoom.isZoomed { review.resetZoom() } }
                    )
                    .onChange(of: shown, initial: true) { _, size in review.zoomFrame = size }

                HStack(spacing: 0) {
                    band(.discard, strength: max(0, -pull))
                    Spacer(minLength: 0)
                    band(.keep, strength: max(0, pull))
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack {
                    header
                    Spacer()
                    filmstrip
                }
                .padding(.horizontal, 20)
                .padding(.top, PlatformLayout.topInset + 70)
                .padding(.bottom, PlatformLayout.bottomInset + 10)
            }
        }
        .transition(.opacity)
    }

    // MARK: Bands

    /// The Discard (left) and Keep (right) targets; they light up as a drag nears them.
    private func band(_ mark: ClusterReview.Mark, strength: CGFloat) -> some View {
        let color = mark == .keep ? Color.green : Color.red
        let committed = strength >= 1
        return VStack(spacing: 8) {
            Image(systemName: mark == .keep ? "checkmark.circle.fill" : "trash.fill")
                .font(.system(size: 26, weight: .bold))
            Text(mark == .keep ? "Keep" : "Discard")
            Image(systemName: mark == .keep ? "arrow.right" : "arrow.left")
        }
        .font(.system(size: 16, weight: .bold, design: .rounded))
        .foregroundColor(.white.opacity(0.55 + 0.45 * strength))
        .scaleEffect(committed ? 1.12 : 1)
        .frame(width: 96)
        .frame(maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [color.opacity(0.25 + 0.55 * strength), color.opacity(0)],
                startPoint: mark == .keep ? .trailing : .leading,
                endPoint: mark == .keep ? .leading : .trailing
            )
        )
        .animation(.easeOut(duration: 0.12), value: committed)
    }

    // MARK: Carousel

    private func carousel(box: CGSize, height: CGFloat) -> some View {
        let spacing = box.height * 0.82
        let vertical = axis == .vertical ? drag.height : 0
        return ZStack {
            ForEach(Array(review.assets.enumerated()), id: \.element.localIdentifier) { i, asset in
                let offset = CGFloat(i - review.index)
                if abs(offset) <= 2 {
                    let isCurrent = i == review.index
                    let isFlying = review.flying?.id == asset.localIdentifier
                    ReviewPhoto(asset: asset, box: box, mark: review.mark(of: asset), pull: isCurrent ? pull : 0,
                                zoom: isCurrent ? review.zoom : PhotoZoom())
                        .scaleEffect(isCurrent ? 1 - 0.1 * abs(pull) : 0.7)
                        .rotationEffect(.degrees(isCurrent ? Double(pull) * 6 : 0))
                        .opacity(isFlying ? 0 : (isCurrent ? 1 : 0.4))
                        .offset(
                            x: isFlying
                                ? (review.flying?.mark == .keep ? box.width : -box.width)
                                : (isCurrent ? sidewaysPull : 0),
                            y: offset * spacing + vertical
                        )
                        .zIndex(isCurrent ? 1 : 0)
                        .onTapGesture {
                            guard !isCurrent else { return }
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { review.show(i) }
                        }
                }
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private func aspect(of asset: PHAsset) -> CGFloat {
        asset.pixelHeight > 0 ? CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight) : 0
    }

    private func pinchGesture(frame: CGSize, center: CGPoint) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard review.flying == nil else { return }
                if zoomAtPinchStart == nil {
                    zoomAtPinchStart = review.zoom
                    pinchedThisTouch = dragInProgress
                    axis = nil
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { drag = .zero }
                }
                guard let start = zoomAtPinchStart else { return }
                // The shown photo sits at the overlay's center
                let point = CGPoint(x: value.startLocation.x - center.x, y: value.startLocation.y - center.y)
                var next = start
                next.setScale(start.scale * value.magnification, around: point, in: frame)
                review.zoom = next
            }
            .onEnded { _ in
                zoomAtPinchStart = nil
                if !dragInProgress { pinchedThisTouch = false }
                if review.zoom.scale < 1.08 { review.resetZoom() }
            }
    }

    private func dragGesture(frame: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard review.flying == nil else { return }
                dragInProgress = true
                if pinchedThisTouch { return }
                // Zoomed in, a drag looks around the photo instead of browsing or marking
                if review.zoom.isZoomed {
                    let start = panAtDragStart ?? review.zoom.pan
                    panAtDragStart = start
                    review.zoom.setPan(CGSize(width: start.width + value.translation.width,
                                              height: start.height + value.translation.height), in: frame)
                    return
                }
                // Pick the axis once per drag so browsing doesn't mark by accident
                if axis == nil {
                    axis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                drag = value.translation
            }
            .onEnded { value in
                dragInProgress = false
                if pinchedThisTouch || panAtDragStart != nil || review.zoom.isZoomed {
                    pinchedThisTouch = false
                    panAtDragStart = nil
                    axis = nil
                    drag = .zero
                    return
                }
                let ended = axis
                axis = nil
                if ended == .horizontal, abs(value.translation.width) >= markDistance {
                    drag = .zero
                    review.commit(value.translation.width > 0 ? .keep : .discard, onComplete: onFinish)
                    return
                }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    if ended == .vertical, abs(value.predictedEndTranslation.height) > 80 {
                        review.move(by: value.predictedEndTranslation.height < 0 ? 1 : -1)
                    }
                    drag = .zero
                }
            }
    }

    // MARK: Header and filmstrip

    private var header: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.15), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close; your marks are kept (Esc)")

            Spacer()

            VStack(spacing: 2) {
                Text("\(review.index + 1) of \(review.assets.count)")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                let left = review.assets.count - review.markedCount
                Text(left == 0 ? "All marked" : "\(left) left to mark")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.6))
            }
            .foregroundColor(.white)

            Spacer()

            Button("Keep Rest") {
                withAnimation { review.keepRest() }
                onFinish()
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(.white.opacity(0.15), in: Capsule())
            .help("Keep every photo you haven't marked")
        }
    }

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(review.assets.enumerated()), id: \.element.localIdentifier) { i, asset in
                        let mark = review.mark(of: asset)
                        AssetThumbnail(asset: asset, height: 52)
                            .saturation(mark == .discard ? 0.3 : 1)
                            .opacity(mark == .discard ? 0.55 : 1)
                            .overlay(alignment: .bottomTrailing) {
                                if let mark { MarkBadge(mark: mark, size: 16).padding(3) }
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(.white, lineWidth: i == review.index ? 2 : 0)
                            )
                            .id(i)
                            .onTapGesture {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { review.show(i) }
                            }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .frame(maxWidth: 640)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: review.index) { _, i in
                withAnimation { proxy.scrollTo(i, anchor: .center) }
            }
        }
    }
}

// MARK: - Pieces

private struct ReviewPhoto: View {
    let asset: PHAsset
    let box: CGSize
    let mark: ClusterReview.Mark?
    /// How far the photo is being dragged toward a band (-1 discard … 1 keep)
    let pull: CGFloat
    var zoom = PhotoZoom()

    @State private var image: PlatformImage? = nil

    private var size: CGSize {
        PlatformLayout.fit(aspect: asset.pixelHeight > 0 ? CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight) : 0, in: box)
    }

    var body: some View {
        ZStack {
            Color(white: 0.18)
            if let image {
                Image(platformImage: image).resizable().scaledToFill()
                    .scaleEffect(zoom.scale)
                    .offset(zoom.pan)
            }
            // Tint toward the band the photo is being dragged at
            (pull > 0 ? Color.green : Color.red).opacity(Double(abs(pull)) * 0.35)
        }
        .frame(width: size.width, height: size.height)
        .saturation(mark == .discard ? 0.35 : 1)
        .opacity(mark == .discard ? 0.6 : 1)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .topTrailing) {
            if let mark { MarkBadge(mark: mark, size: 30).padding(12) }
        }
        .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
        .task(id: asset.localIdentifier) {
            image = await PhotoThumbnails.load(asset, side: max(box.width, box.height) * 2)
        }
        // Zooming in fetches a sharper copy
        .task(id: zoom.isZoomed) {
            guard zoom.isZoomed,
                  let sharp = await PhotoThumbnails.load(asset, side: PhotoSorter.detailSize.width) else { return }
            image = sharp
        }
    }
}

private struct MarkBadge: View {
    let mark: ClusterReview.Mark
    let size: CGFloat

    var body: some View {
        Image(systemName: mark == .keep ? "checkmark.circle.fill" : "trash.circle.fill")
            .font(.system(size: size))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, mark == .keep ? Color.green : Color.red)
            .shadow(color: .black.opacity(0.4), radius: 3)
    }
}
