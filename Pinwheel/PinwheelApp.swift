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
            #if os(macOS)
            DesktopView()
            #else
            ContentView()
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 760)
        .commands {
            // ⌘Z belongs to the toolbar's Undo Sort button, not the text undo stack
            CommandGroup(replacing: .undoRedo) {}
        }
        #endif
    }
}
