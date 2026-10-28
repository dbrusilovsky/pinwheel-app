//
//  PinwheelApp.swift
//  Pinwheel
//
//  Created by Daniel Brusilovsky on 5/24/26.
//

import SwiftUI

@main
struct PinwheelApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 820)
        .commands {
            // ⌘Z belongs to the pinwheel's Undo button (undo last sort), not text editing
            CommandGroup(replacing: .undoRedo) {}
        }
        #endif
    }
}
