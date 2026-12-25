// SPDX-License-Identifier: Apache-2.0
import SwiftUI
import SwiftUIMDCore

/// 0.2.0 (P1-6): true lazy document mode. Every top-level block is a row
/// that prepares its native layout only when the lazy stack first shows it;
/// rows share the document's one semantic plan and the process-wide layout
/// cache, and `.documentFlow` edges give the stack the document's rhythm.
/// SwiftUI estimates the height of rows it has not shown yet. Row identity
/// is the block's navigation anchor, so a host navigator can scroll to a
/// top-level target that was never shown.
@MainActor
struct NativeSemanticLazyDocument: View {
    let request: SemanticMarkdownRequest
    let highlighting: NativeCodeHighlightOptions?
    let richProvider: (any NativeRichArtifactProvider)?
    let mathPointSize: Double
    let links: (any NativeLinkAuthority)?
    let navigator: (any NativeDocumentNavigator)?

    var body: some View {
        if let document = request.prepared {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(document.blocks.filter { !$0.isPageMark }) { block in
                    row(block, in: document)
                        .id(NativeSemanticAnchor(blockID: block.id))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(NativeLazyTextSelection(lazy: true))
        }
    }

    private func row(_ block: PreparedBlock, in document: PreparedMarkdownDocument) -> some View {
        let source = document.source(of: block).map(String.init)
            ?? BlockDisplayProjection.preview(block, document.configuration)
        return NativeSemanticSourceContent(
            request: .success(SemanticMarkdownRequest(document: document, block: block.id,
                style: request.style, adjustments: request.adjustments)),
            layout: .eager, highlighting: highlighting, richProvider: richProvider,
            mathPointSize: mathPointSize, source: source, links: links, navigator: navigator,
            edges: .documentFlow, blockSource: source)
    }
}
