//
//  PinwheelTests.swift
//  PinwheelTests
//
//  Created by Daniel Brusilovsky on 5/24/26.
//

import Foundation
import Testing
@testable import Pinwheel

@MainActor
struct ConfigStoreTests {
    private let album = SortAction.addToAlbum(id: "album-1", title: "Trips")

    // Each test gets its own UserDefaults key so runs don't leak into each other
    private func freshKey() -> String {
        let key = "test.config.\(UUID().uuidString)"
        UserDefaults.standard.removeObject(forKey: key)
        return key
    }

    @Test func bindingsSurviveRelaunch() {
        let key = freshKey()
        let store = ConfigStore(storageKey: key)
        store.set(album, for: "N")
        store.set(.delete, for: "S")

        let reloaded = ConfigStore(storageKey: key)
        #expect(reloaded.bindings == ["N": album, "S": .delete])
    }

    @Test func removingBindingPersists() {
        let key = freshKey()
        let store = ConfigStore(storageKey: key)
        store.set(.hide, for: "a")
        store.set(nil, for: "a")
        #expect(ConfigStore(storageKey: key).bindings.isEmpty)
    }

    @Test func newSetupArchivesCurrentOne() {
        let key = freshKey()
        let store = ConfigStore(storageKey: key)
        store.set(album, for: "a")
        store.switchTo(nil)

        #expect(store.bindings.isEmpty)
        #expect(store.recent.map(\.bindings) == [["a": album]])
        #expect(ConfigStore(storageKey: key).recent.count == 1)
    }

    @Test func switchingBackDoesNotDuplicate() {
        let key = freshKey()
        let store = ConfigStore(storageKey: key)
        store.set(album, for: "a")
        store.switchTo(nil)
        store.set(.delete, for: "d")
        store.switchTo(store.recent[0])

        // The restored setup leaves the list; the one it replaced joins it
        #expect(store.bindings == ["a": album])
        #expect(store.recent.map(\.bindings) == [["d": .delete]])
    }

    @Test func emptySetupIsNotArchived() {
        let store = ConfigStore(storageKey: freshKey())
        store.switchTo(nil)
        #expect(store.recent.isEmpty)
    }

    @Test func summaryListsDistinctActions() {
        let config = SortConfig(bindings: ["a": album, "b": album, "d": .delete])
        #expect(config.summary == "Delete, Trips")
    }
}

struct BurstGroupingTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func timeClustersSplitOnLongGaps() {
        let dates = [0, 20, 75, 400, 401, 2000].map { t0.addingTimeInterval($0) }
        #expect(BurstGrouping.timeClusters(dates: dates, maxGap: 60) == [0..<3, 3..<5, 5..<6])
    }

    @Test func gapExactlyAtLimitStaysTogether() {
        let dates = [0, 60].map { t0.addingTimeInterval($0) }
        #expect(BurstGrouping.timeClusters(dates: dates, maxGap: 60) == [0..<2])
    }

    @Test func noDatesNoClusters() {
        #expect(BurstGrouping.timeClusters(dates: [], maxGap: 60).isEmpty)
    }

    @Test func similarRunsSplitWhereNeighborsDiffer() {
        // 5 photos: 0~1~2 alike, 2→3 very different, 3~4 alike
        let runs = BurstGrouping.similarRuns(distances: [0.2, 0.3, 0.9, 0.1], threshold: 0.6)
        #expect(runs == [0..<3, 3..<5])
    }

    @Test func unknownDistanceAlwaysSplits() {
        let runs = BurstGrouping.similarRuns(distances: [0.1, nil, 0.1], threshold: 0.6)
        #expect(runs == [0..<2, 2..<4])
    }

    @Test func singlePhotoIsOneRun() {
        #expect(BurstGrouping.similarRuns(distances: [], threshold: 0.6) == [0..<1])
    }
}

struct BatchWindowTests {
    // Library of 10 photos; the batch starts as photos 4, 5, 6
    private func window() -> BatchWindow { BatchWindow(range: 4..<7, libraryCount: 10) }

    @Test func showsOneNeighborOnEachSide() {
        let w = window()
        #expect(w.visible == [3, 4, 5, 6, 7])
        #expect(w.state(of: 3) == .neighbor)
        #expect(w.state(of: 7) == .neighbor)
    }

    @Test func selectingNeighborGrowsAndRevealsNext() {
        var w = window()
        w.tap(7)
        #expect(w.included == [4, 5, 6, 7])
        #expect(w.visible == [3, 4, 5, 6, 7, 8])
        w.tap(3)
        #expect(w.visible.first == 2)
    }

    @Test func deselectingMiddleKeepsItInPlace() {
        var w = window()
        w.tap(5)
        #expect(w.included == [4, 6])
        #expect(w.state(of: 5) == .excluded)
        #expect(w.visible == [3, 4, 5, 6, 7])
        w.tap(5)
        #expect(w.included == [4, 5, 6])
    }

    @Test func deselectingAnEndShrinksPastOriginal() {
        var w = window()
        w.tap(6)
        #expect(w.included == [4, 5])
        #expect(w.visible == [3, 4, 5, 6])  // 6 is now the neighbor, 7 is gone
        #expect(w.state(of: 6) == .neighbor)
    }

    @Test func shrinkingSkipsLeftOutPhotosAtTheEdge() {
        var w = window()
        w.tap(5)  // leave out the middle
        w.tap(6)  // then the end: 5 and 6 both fall out
        #expect(w.included == [4])
        #expect(w.visible == [3, 4, 5])
    }

    @Test func lastPhotoCannotBeDeselected() {
        var w = BatchWindow(range: 4..<5, libraryCount: 10)
        w.tap(4)
        #expect(w.included == [4])
    }

    @Test func noNeighborsPastLibraryEnds() {
        let w = BatchWindow(range: 0..<10, libraryCount: 10)
        #expect(w.neighborBefore == nil)
        #expect(w.neighborAfter == nil)
        #expect(w.visible == Array(0..<10))
    }
}
