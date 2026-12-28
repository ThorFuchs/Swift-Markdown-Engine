// SPDX-License-Identifier: Apache-2.0
import MarkdownReference
import PaperAndGlass
public import SwiftUI

/// The whole gallery: the entries in the sidebar, the chosen one beside it.
public struct GalleryView: View {
    @State private var model: GalleryModel

    public init() { self.init(model: GalleryModel(defaults: .standard)) }

    init(model: GalleryModel) { _model = State(initialValue: model) }

    public var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 240, ideal: 300, max: 400)
        } detail: {
            NavigationStack {
                detail.toolbar {
                    ToolbarItem(placement: .primaryAction) { StyleMenu(model: model) }
                }
            }
        }
        .windowMaterial()
        .focusedSceneValue(\.galleryModel, model)
    }

    @ViewBuilder private var detail: some View {
        switch model.page {
        case .playground: PlaygroundView(model: model)
        case .entry:
            if let entry = model.entry {
                // A new identity, so that each entry starts at its top.
                EntryView(model: model, entry: entry).id(entry.id)
            }
        case .overview, nil: OverviewView(model: model)
        }
    }
}

private struct Sidebar: View {
    @Bindable var model: GalleryModel
    @FocusState private var isSearching: Bool

    var body: some View {
        List(selection: $model.page) {
            if model.search.trimmingCharacters(in: .whitespaces).isEmpty {
                Label("Overview", systemImage: "square.grid.2x2").tag(Page.overview)
                Label("Playground", systemImage: "pencil.and.scribble").tag(Page.playground)
                ForEach(model.reference.chapters) { chapter in
                    Section(chapter.title) {
                        ForEach(chapter.entries) { EntryLabel(entry: $0).tag(Page.entry($0.id)) }
                    }
                }
            } else {
                ForEach(results) { EntryLabel(entry: $0).tag(Page.entry($0.id)) }
            }
        }
        .overlay {
            if results.isEmpty { ContentUnavailableView.search(text: model.search) }
        }
        .searchable(text: $model.search, placement: .sidebar, prompt: "Bold, table, [^1]")
        .searchFocused($isSearching)
        .onSubmit(of: .search) { if let first = results.first { model.page = .entry(first.id) } }
        .focusedSceneValue(\.searchIsActive, Binding { isSearching } set: { isSearching = $0 })
        .navigationTitle("Markdown")
    }

    private var results: [Reference.Entry] { model.reference.search(model.search) }
}

/// Chooses the style of the results.
struct StyleMenu: View {
    @Bindable var model: GalleryModel

    var body: some View {
        Menu("Style", systemImage: "paintpalette") {
            StylePicker(model: model)
        }
        .help("The style of the results")
    }
}

struct StylePicker: View {
    @Bindable var model: GalleryModel

    var body: some View {
        Picker("Style", selection: $model.styleName) {
            ForEach(ReadingStyle.all) { Text($0.name).tag($0.name) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}
