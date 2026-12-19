// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftGFM
import SwiftUIMDCore

/// Optional source-driven rich document (NR09B.7c.3). The same semantic
/// session and block views are used; only the explicitly supplied producer
/// may generate artwork. Width/layout changes are not producer keys.
@MainActor
public struct NativeRichMarkdownView: View {
    let semanticRequest: Result<SemanticMarkdownRequest, any Error>
    private let source: String
    private let provider: any NativeRichArtifactProvider
    private let mathPointSize: Double
    private let layout: MarkdownLayoutMode
    private let codeHighlighting: NativeCodeHighlightOptions?
    private let links: (any NativeLinkAuthority)?
    private let navigator: (any NativeDocumentNavigator)?

    /// Without `style`, the embedded canonical default resolved theme is
    /// used; the color mode follows the environment's color scheme.
    public init(markdown: String, provider: any NativeRichArtifactProvider,
                configuration: MarkdownConfiguration = .gfm,
                style: SemanticStyleSnapshot? = nil,
                adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
                mathPointSize: Double = 18,
                layout: MarkdownLayoutMode = .eager,
                mathRecognition: MarkdownMathRecognition = .enabled,
                codeHighlighting: NativeCodeHighlightOptions? = nil,
                links: (any NativeLinkAuthority)? = nil,
                navigator: (any NativeDocumentNavigator)? = nil) {
        self.semanticRequest = NativeSemanticSourceRequest.make(markdown: markdown,
            configuration: configuration, mathRecognition: mathRecognition, style: style,
            adjustments: adjustments)
        self.source = markdown
        self.provider = provider
        self.mathPointSize = mathPointSize.isFinite ? mathPointSize : 0
        self.layout = layout
        self.codeHighlighting = codeHighlighting
        self.links = links
        self.navigator = navigator
    }

    public var body: some View {
        NativeSemanticSourceContent(request: semanticRequest, layout: layout,
            highlighting: codeHighlighting, richProvider: provider, mathPointSize: mathPointSize,
            source: source, links: links,
            navigator: navigator)
    }
}
