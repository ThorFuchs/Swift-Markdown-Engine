// SPDX-License-Identifier: Apache-2.0
import AppKit
import MarkdownGallery
import SwiftUI

/// `swift run markdown-gallery` opens the gallery as a Mac app.
@main
struct GalleryMacApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        WindowGroup("Markdown Gallery") {
            GalleryView().frame(minWidth: 820, minHeight: 520)
        }
        .defaultSize(width: 1280, height: 820)
        .commands { GalleryCommands() }
    }
}

/// A command-line executable starts as a background process. This makes it a regular app with a Dock icon.
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
}
