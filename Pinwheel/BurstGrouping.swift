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
