// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftGFM
import SwiftUIMDCore

/// NR09B.7c.3: the one source-driven semantic presentation behind both
/// public views. A style-less view uses the embedded, donor-verified
/// canonical default; no hand-written defaults or second resolver.
enum NativeSemanticSourceRequest {
    /// NR10.5 R2b: a host-prepared document; never parsed again.
    static func make(document: PreparedMarkdownDocument, block: PreparedNodeID? = nil,
        style: SemanticStyleSnapshot?,
        adjustments: SemanticStyleContract.ReaderThemeAdjustments) -> Result<SemanticMarkdownRequest, any Error> {
        Result {
            SemanticMarkdownRequest(document: document, block: block,
                style: try style ?? SemanticStyleSnapshot.canonicalDefault(), adjustments: adjustments)
        }
    }

    static func make(markdown: String, configuration: MarkdownConfiguration,
        mathRecognition: MarkdownMathRecognition, style: SemanticStyleSnapshot?,
        adjustments: SemanticStyleContract.ReaderThemeAdjustments) -> Result<SemanticMarkdownRequest, any Error> {
        Result {
            SemanticMarkdownRequest(source: .init(markdown, configuration: configuration,
                mathRecognition: mathRecognition),
                style: try style ?? SemanticStyleSnapshot.canonicalDefault(), adjustments: adjustments)
        }
    }

    /// Every presentation input, derived from the request and the actual
    /// environment. Width is the measured whole-point container width.
    @MainActor
    static func inputs(_ request: SemanticMarkdownRequest, colorScheme: ColorScheme, width: Double,
        resources: NativeImageResources?, highlighting: NativeCodeHighlightOptions?,
        richProvider: (any NativeRichArtifactProvider)?, mathPointSize: Double,
        links: (any NativeLinkAuthority)? = nil,
        navigator: (any NativeDocumentNavigator)? = nil,
        language: SemanticAccessibilityStrings.Language = .english,
        admission: SpecialContentAdmission = .standard,
        engineCatalog: MarkdownEngineCatalog = .none,
        codeThemes: MarkdownCodeThemes? = nil,
        edges: MarkdownBlockEdges = .hostOwned)
        -> NativeSemanticPresentationInputs {
        let dark = colorScheme == .dark
        // 0.2.0 (P0-7): host themes win over the options' themes.
        let theme = codeThemes.map { dark ? $0.dark : $0.light }
            ?? highlighting.map { dark ? $0.dark : $0.light }
        return .init(request: request, mode: dark ? .dark : .light, width: width,
            imageCatalog: resources?.identity,
            highlightProvider: highlighting.map { ObjectIdentifier($0.provider) },
            codeTheme: theme,
            richProvider: richProvider.map { ObjectIdentifier($0) },
            mathPointSize: mathPointSize, linkAuthority: links.map { ObjectIdentifier($0) },
            navigator: navigator.map { ObjectIdentifier($0) }, language: language, admission: admission,
            engineCatalog: engineCatalog, edges: edges)
    }
}

/// One published presentation, with all of its revision-bound bindings.
@MainActor
struct NativeSemanticPresentationView: View {
    let presentation: NativeSemanticPresentation
    let layout: MarkdownLayoutMode

    var body: some View {
        NativeSemanticSequenceView(preparation: presentation.preparation,
            codeHighlights: presentation.codeHighlights, richArtwork: presentation.richArtwork,
            images: presentation.images, layout: layout, links: presentation.links,
            notes: presentation.notes)
            // 0.2.0 (P0-5): `.documentFlow` block edges.
            .padding(.top, CGFloat(presentation.topInset))
    }
}

@MainActor
struct NativeSemanticSourceContent: View {
    let request: Result<SemanticMarkdownRequest, any Error>
    let layout: MarkdownLayoutMode
    let highlighting: NativeCodeHighlightOptions?
    let richProvider: (any NativeRichArtifactProvider)?
    let mathPointSize: Double
    let source: String
    var links: (any NativeLinkAuthority)? = nil
    var navigator: (any NativeDocumentNavigator)? = nil
    /// 0.2.0 (P0-5): outer edges of a block view.
    var edges: MarkdownBlockEdges = .hostOwned
    /// 0.2.0 (P0-6): a block view's own source; nil for a document view.
    var blockSource: String? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.markdownArtworkProvider) private var environmentArtwork
    @Environment(\.markdownCodeThemes) private var codeThemes
    @Environment(\.markdownRefusalHandler) private var refusalHandler
    @Environment(\.locale) private var locale
    private var strings: SemanticAccessibilityStrings { .init(localeIdentifier: locale.identifier) }
    @Environment(\.nativeImageResources) private var resources
    @Environment(\.markdownSpecialContentAdmission) private var admission
    @Environment(\.markdownEngineCatalog) private var engineCatalog
    // NR10.5 R2b/R3: plans and engines are shared by every view.
    @State private var session = NativeSemanticDocumentSession(plans: .shared, engines: .shared)
    @State private var width: Double = 0

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: Double.self) { proxy in
                Double(proxy.size.width.rounded(.down))
            } action: { width = $0 }
    }

    /// 0.2.0 (P0-1): the view's own provider, then the environment's.
    private var artworkProvider: (any NativeRichArtifactProvider)? {
        richProvider ?? environmentArtwork?.provider
    }

    @ViewBuilder private var content: some View {
        switch request {
        case .failure(let error):
            failure(String(describing: error), blockLocal: false, block: nil)
        case .success(let request) where layout == .lazy && request.block == nil && request.prepared != nil:
            // 0.2.0 (P1-6): a lazy prepared document lays out each top-level
            // block only when its row appears.
            NativeSemanticLazyDocument(request: request, highlighting: highlighting,
                richProvider: richProvider, mathPointSize: mathPointSize, links: links, navigator: navigator)
        case .success(let request):
            let richProvider = artworkProvider
            let inputs = NativeSemanticSourceRequest.inputs(request, colorScheme: colorScheme,
                width: width, resources: resources, highlighting: highlighting,
                richProvider: richProvider, mathPointSize: mathPointSize, links: links,
                navigator: navigator,
                language: strings.language, admission: admission, engineCatalog: engineCatalog,
                codeThemes: codeThemes, edges: edges)
            Group {
                switch session.phase(for: inputs) {
                case .idle, .loading:
                    if request.prepared != nil {
                        // NR10.5 R2c: a prepared document never shows a
                        // preparation phase; it is presented as soon as
                        // the container width is known.
                        Color.clear.frame(height: 0)
                    } else {
                        ProgressView { Text(verbatim: strings.preparingDocument) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .ready(let presentation):
                    NativeSemanticPresentationView(presentation: presentation, layout: layout)
                        .modifier(NativeTextMarksBinding(block: request.block,
                            preparation: presentation.preparation))
                case .failed(let reason):
                    failure(reason, blockLocal: session.failureIsBlockLocal, block: request.block)
                }
            }
            .onChange(of: inputs, initial: true) {
                // NR10.5 R2c: synchronous for prepared documents, in the
                // update that changed the inputs; never in the view body.
                session.present(inputs, resources: resources, highlighting: highlighting,
                    richProvider: richProvider, links: links, navigator: navigator)
            }
            .onDisappear { session.releaseEngines() }
            .task(id: inputs) {
                // No preparation before the container has a real width.
                guard inputs.width > 0 else { return }
                await session.load(inputs, resources: resources, highlighting: highlighting,
                    richProvider: richProvider, links: links, navigator: navigator)
            }
        }
    }
}

extension NativeSemanticSourceContent {
    /// 0.2.0 (P0-6): a block view never shows the document; a document-level
    /// refusal inside a block view is a compact placeholder.
    @ViewBuilder
    func failure(_ reason: String, blockLocal: Bool, block: PreparedNodeID?) -> some View {
        Group {
            if let blockSource {
                NativeSemanticBlockFailure(reason: reason, source: blockSource, compact: !blockLocal,
                    strings: strings)
            } else {
                NativeSemanticSourceFailure(reason: reason, source: source, strings: strings)
            }
        }
        .onAppear { refusalHandler?.action(block, reason) }
        .onChange(of: reason) { refusalHandler?.action(block, reason) }
    }
}

/// 0.2.0 (P0-6): a refused block view shows its own block's source; a
/// document-level refusal is a compact placeholder over that source.
@MainActor
private struct NativeSemanticBlockFailure: View {
    let reason: String
    let source: String
    let compact: Bool
    let strings: SemanticAccessibilityStrings

    var body: some View {
        let preview = String(source.prefix(4096))
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(verbatim: strings.preparationFailed) } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .help(Text(verbatim: reason))
            Text(verbatim: preview)
                .font(.system(.body, design: .monospaced))
                .lineLimit(compact ? 3 : nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A refused style, profile or preparation never makes the source vanish.
@MainActor
private struct NativeSemanticSourceFailure: View {
    let reason: String
    let source: String
    let strings: SemanticAccessibilityStrings

    var body: some View {
        let preview = String(source.prefix(4096))
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(verbatim: strings.preparationFailed) } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
                .font(.headline)
            Text(verbatim: reason).font(.caption)
            Text(verbatim: preview).font(.system(.body, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
            if source.count > preview.count {
                Text(verbatim: strings.sourcePreviewTruncated).font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
