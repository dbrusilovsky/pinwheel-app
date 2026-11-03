import CoreGraphics

// MARK: - Photo Zoom

/// Pinch-zoom and pan for a photo that zooms inside its own frame. Points
/// and pans are measured from the frame's center, so a view applies it as
/// `.scaleEffect(scale).offset(pan)` before clipping to the frame.
nonisolated struct PhotoZoom: Equatable {
    static let maxScale: CGFloat = 6

    private(set) var scale: CGFloat = 1
    private(set) var pan: CGSize = .zero

    var isZoomed: Bool { scale > 1.01 }

    /// Zooms to `newScale` (kept within 1…maxScale), holding whatever is
    /// under `point` in place on screen.
    mutating func setScale(_ newScale: CGFloat, around point: CGPoint = .zero, in frame: CGSize) {
        let clamped = min(max(newScale, 1), Self.maxScale)
        let ratio = clamped / scale
        pan = CGSize(width:  point.x - (point.x - pan.width)  * ratio,
                     height: point.y - (point.y - pan.height) * ratio)
        scale = clamped
        clampPan(in: frame)
    }

    mutating func setPan(_ newPan: CGSize, in frame: CGSize) {
        pan = newPan
        clampPan(in: frame)
    }

    // Never pan past the photo's edges
    private mutating func clampPan(in frame: CGSize) {
        let maxX = frame.width  * (scale - 1) / 2
        let maxY = frame.height * (scale - 1) / 2
        pan = CGSize(width:  min(max(pan.width,  -maxX), maxX),
                     height: min(max(pan.height, -maxY), maxY))
    }
}
