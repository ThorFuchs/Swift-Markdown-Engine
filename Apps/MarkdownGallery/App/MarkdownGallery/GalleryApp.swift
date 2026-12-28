// SPDX-License-Identifier: Apache-2.0
import MarkdownGallery
import SwiftUI

/// Markdown Gallery as a sandboxed app for Mac, iPhone and iPad. It loads nothing from the network.
/// The sandbox allows outgoing connections only because WebKit, which some diagram engines run in, doesn't start
/// without them.
@main
struct GalleryApp: App {
    var body: some Scene {
        WindowGroup {
            GalleryView()
                #if os(macOS)
                .frame(minWidth: 820, minHeight: 520)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 820)
        #endif
        .commands { GalleryCommands() }
    }
}
