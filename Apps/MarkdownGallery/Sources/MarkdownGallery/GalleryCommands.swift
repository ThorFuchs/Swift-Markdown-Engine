// SPDX-License-Identifier: Apache-2.0
public import SwiftUI

extension FocusedValues {
    /// The model of the front window.
    @Entry var galleryModel: GalleryModel?
    /// Puts the cursor into the search field.
    @Entry var searchAction: (() -> Void)?
}

/// The gallery's menus.
public struct GalleryCommands: Commands {
    @FocusedValue(\.galleryModel) private var model
    @FocusedValue(\.searchAction) private var search

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Search the Reference") { search?() }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(search == nil)
        }
        CommandGroup(after: .sidebar) {
            Group {
                Button("Overview") { model?.page = .overview }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Playground") { model?.page = .playground }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Divider()
                Button("Next Entry") { model?.step(by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Button("Previous Entry") { model?.step(by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Divider()
                Menu("Style") { if let model { StylePicker(model: model) } }
                Divider()
            }
            .disabled(model == nil)
        }
    }
}
