// SPDX-License-Identifier: Apache-2.0
import PaperAndGlass
import SwiftUI

/// A page of one's own: the source beside the result, or above it where there is less room.
struct PlaygroundView: View {
    @Bindable var model: GalleryModel
    @State private var isWide = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            SourceEditor(text: $model.playground)
                .paperPanel()
            ScrollViewReader { scroll in
                ScrollView {
                    ResultView(source: model.playground, style: model.style, scroll: scroll)
                        .padding(Spacing.xxl)
                }
                #if os(iOS)
                .background(model.style.paper(for: colorScheme))
                #endif
            }
            .paperPanel(fill: model.style.paper(for: colorScheme))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 620 } action: { isWide = $0 }
        .navigationTitle("Playground")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                CopyButton(text: model.playground)
                ShareLink(item: model.playground)
                    .help("Share the Markdown source")
            }
        }
    }
}
