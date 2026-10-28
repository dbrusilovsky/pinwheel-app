import Foundation

// MARK: - Burst Grouping

/// The grouping rules behind the Burst Lab, kept free of PhotoKit so they
/// can be unit tested.
nonisolated enum BurstGrouping {
    /// Splits time-ordered dates into runs where each photo was taken within
    /// `maxGap` seconds of the one before it.
    static func timeClusters(dates: [Date], maxGap: TimeInterval) -> [Range<Int>] {
        guard !dates.isEmpty else { return [] }
        var runs: [Range<Int>] = []
        var start = 0
        for i in 1..<dates.count where dates[i].timeIntervalSince(dates[i - 1]) > maxGap {
            runs.append(start..<i)
            start = i
        }
        runs.append(start..<dates.count)
        return runs
    }

    /// Splits a run of photos wherever neighbors look too different.
    /// `distances[i]` is the feature-print distance between photo i and i+1;
    /// nil (couldn't compare) always splits.
    static func similarRuns(distances: [Double?], threshold: Double) -> [Range<Int>] {
        let count = distances.count + 1
        var runs: [Range<Int>] = []
        var start = 0
        for (i, distance) in distances.enumerated() {
            guard let distance, distance <= threshold else {
                runs.append(start..<(i + 1))
                start = i + 1
                continue
            }
        }
        runs.append(start..<count)
        return runs
    }
}

// MARK: - Batch Window

/// A proposed batch's extent over the time-ordered library, plus photos
/// inside it that the user left out. One greyed neighbor is offered on
/// each side. Selecting a neighbor grows the window; deselecting a photo
/// at either end shrinks it, so that photo becomes the new neighbor.
nonisolated struct BatchWindow: Equatable {
    enum State { case included, excluded, neighbor }

    private(set) var lower: Int
    /// Inclusive
    private(set) var upper: Int
    private(set) var excluded: Set<Int> = []
    let libraryCount: Int

    init(range: Range<Int>, libraryCount: Int) {
        lower = range.lowerBound
        upper = range.upperBound - 1
        self.libraryCount = libraryCount
    }

    var included: [Int] { (lower...upper).filter { !excluded.contains($0) } }
    var neighborBefore: Int? { lower > 0 ? lower - 1 : nil }
    var neighborAfter: Int? { upper + 1 < libraryCount ? upper + 1 : nil }

    /// Everything to show, in order: neighbor, the window, neighbor.
    var visible: [Int] {
        [neighborBefore].compactMap { $0 } + Array(lower...upper) + [neighborAfter].compactMap { $0 }
    }

    func state(of index: Int) -> State {
        if index < lower || index > upper { return .neighbor }
        return excluded.contains(index) ? .excluded : .included
    }

    mutating func tap(_ index: Int) {
        switch state(of: index) {
        case .neighbor:
            if index == lower - 1 { lower -= 1 }
            else if index == upper + 1 { upper += 1 }
        case .excluded:
            excluded.remove(index)
        case .included:
            guard included.count > 1 else { return }
            excluded.insert(index)
            // Left-out photos at the ends fall out of the window
            while excluded.contains(lower) { excluded.remove(lower); lower += 1 }
            while excluded.contains(upper) { excluded.remove(upper); upper -= 1 }
        }
    }
}
