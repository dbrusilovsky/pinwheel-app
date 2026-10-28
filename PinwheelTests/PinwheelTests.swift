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
