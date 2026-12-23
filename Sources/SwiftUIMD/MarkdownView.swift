// SPDX-License-Identifier: Apache-2.0
import SwiftUI

import SwiftGFM
import SwiftUIMDCore

/// The host owns the scroll container, paper, padding and selection.
/// Eager is the previous deterministic offscreen/short-document behavior.
/// Lazy creates only the top-level block views SwiftUI currently needs.
/// 0.2.0 (P1-6): for a prepared document, lazy also prepares each top-level
/// block's native layout only when its row first appears, so a long document
/// opens in time independent of its length.
public enum MarkdownLayoutMode: Sendable, Equatable {
    case eager, lazy
}

/// 0.2.0 (P0-5): the outer edges of a block view in a host-owned stack.
public enum MarkdownBlockEdges: Sendable, Equatable {
    /// No outer spacing: the host owns every edge (the default).
    case hostOwned
    /// Document rhythm: the view's top padding is the collapsed gap to the
    /// previous top-level block (`PreparedMarkdownDocument.gap(before:…)`),
    /// and it has no bottom edge. A stack of such views, one per top-level
    /// block, spaces its rows like one document view.
    case documentFlow
}

@MainActor
public struct MarkdownView: View {
    /// NR09B.7c.3: the source-driven semantic request.
    let semanticRequest: Result<SemanticMarkdownRequest, any Error>
    private let source: String
    private let layout: MarkdownLayoutMode
    private let codeHighlighting: NativeCodeHighlightOptions?
    private let links: (any NativeLinkAuthority)?
    private let navigator: (any NativeDocumentNavigator)?
    private let artwork: (any NativeRichArtifactProvider)?
    private let mathPointSize: Double
    private let edges: MarkdownBlockEdges
    /// 0.2.0 (P0-6): set for a block view; a refusal shows this, never the
    /// document.
    let blockSource: String?

    /// NR10.5 R2b: renders a document the host already prepared, for example
    /// with `MarkdownPreparer` off the main actor when the text changed. The
    /// view never parses; recognition, admission limits and configuration are
    /// the document's own. Its content-derived revision lets every view of
    /// identical input share one semantic plan. Without `style`, the
    /// embedded canonical default resolved theme is used.
    ///
    /// 0.2.0 (P0-1): `artwork` renders admitted formulas and diagrams. It
    /// takes precedence over `markdownArtworkProvider(_:)` and the engine
    /// catalog. Results are shared process-wide by content (P0-2).
    /// `mathPointSize` overrides the artwork size; nil (the default) uses
    /// the style's size of each occurrence's role.
    public init(document: PreparedMarkdownDocument,
                style: SemanticStyleSnapshot? = nil,
                adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
                layout: MarkdownLayoutMode = .eager,
                codeHighlighting: NativeCodeHighlightOptions? = nil,
                links: (any NativeLinkAuthority)? = nil,
                navigator: (any NativeDocumentNavigator)? = nil,
                artwork: (any NativeRichArtifactProvider)? = nil,
                mathPointSize: Double? = nil) {
        self.semanticRequest = NativeSemanticSourceRequest.make(document: document, style: style,
            adjustments: adjustments)
        self.source = document.source
        self.layout = layout
        self.codeHighlighting = codeHighlighting
        self.links = links
        self.navigator = navigator
        self.artwork = artwork
        self.mathPointSize = Self.explicitSize(mathPointSize)
        self.edges = .hostOwned
        self.blockSource = nil
    }

    /// Renders one top-level block of a prepared document, so a host can
    /// split a long document into many views (for example in a lazy list).
    /// The view keeps the document's context: revision, endnote numbering
    /// and reference definitions. Views of the same document share one
    /// semantic plan; each prepares only its own block's layout. A block
    /// that is not a top-level block of `document` is refused visibly.
    ///
    /// 0.2.0:
    /// - When the document is prepared again (a new revision) and this
    ///   block's `PreparedBlock.contentKey` and every other input are
    ///   unchanged, the view keeps its presentation: no new layout, no
    ///   artwork or code requests, no flash (P0-3).
    /// - Artwork, images and code highlighting are budgeted per block view
    ///   (32 artworks, 32 images, 32 code blocks, 128 attachments) (P0-4).
    /// - `edges: .documentFlow` adds the collapsed gap to the previous
    ///   top-level block as top padding (P0-5).
    /// - A refusal shows this block's own source: `fallbackSource` when
    ///   given, otherwise the block's exact UTF-8 range of the document
    ///   source; never the whole document (P0-6).
    /// - `artwork` and `mathPointSize` as in `init(document:…)` (P0-1).
    public init(block: PreparedBlock, in document: PreparedMarkdownDocument,
                style: SemanticStyleSnapshot? = nil,
                adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
                codeHighlighting: NativeCodeHighlightOptions? = nil,
                links: (any NativeLinkAuthority)? = nil,
                navigator: (any NativeDocumentNavigator)? = nil,
                artwork: (any NativeRichArtifactProvider)? = nil,
                mathPointSize: Double? = nil,
                edges: MarkdownBlockEdges = .hostOwned,
                fallbackSource: Substring? = nil) {
        self.semanticRequest = NativeSemanticSourceRequest.make(document: document, block: block.id,
            style: style, adjustments: adjustments)
        // Block byte ranges come from Swift-GFM 1.3.0, never from backend
        // line/column positions.
        // A block of another revision has no range in this source; its
        // prepared text keeps the refusal readable.
        let own = fallbackSource.map(String.init)
            ?? (block.id.revision == document.revision ? document.source(of: block).map(String.init) : nil)
            ?? BlockDisplayProjection.preview(block, document.configuration)
        self.source = own
        self.blockSource = own
        self.layout = .eager
        self.codeHighlighting = codeHighlighting
        self.links = links
        self.navigator = navigator
        self.artwork = artwork
        self.mathPointSize = Self.explicitSize(mathPointSize)
        self.edges = edges
    }

    /// Convenience: prepares `markdown` through the session's preparation
    /// cache, outside the view body, then renders it like `init(document:)`.
    /// Without `style`, the embedded canonical default resolved theme is
    /// used; the color mode follows the environment's color scheme. Only
    /// `markdownV2` is admitted. Links stay inert unless a host `links`
    /// authority admits them (NR09C.1); activation reaches only that
    /// authority, never the system.
    public init(markdown: String, configuration: MarkdownConfiguration = .gfm,
                style: SemanticStyleSnapshot? = nil,
                adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
                layout: MarkdownLayoutMode = .eager,
                mathRecognition: MarkdownMathRecognition = .disabled,
                codeHighlighting: NativeCodeHighlightOptions? = nil,
                links: (any NativeLinkAuthority)? = nil,
                navigator: (any NativeDocumentNavigator)? = nil) {
        self.semanticRequest = NativeSemanticSourceRequest.make(markdown: markdown,
            configuration: configuration, mathRecognition: mathRecognition, style: style,
            adjustments: adjustments)
        self.source = markdown
        self.layout = layout
        self.codeHighlighting = codeHighlighting
        self.links = links
        self.navigator = navigator
        self.artwork = nil
        self.mathPointSize = 0
        self.edges = .hostOwned
        self.blockSource = nil
    }

    /// Outside 1...128 (or nil) the size derives from the style.
    private static func explicitSize(_ value: Double?) -> Double {
        guard let value, value.isFinite, (1...128).contains(value) else { return 0 }
        return value
    }

    public var body: some View {
        NativeSemanticSourceContent(request: semanticRequest, layout: layout,
            highlighting: codeHighlighting, richProvider: artwork, mathPointSize: mathPointSize,
            source: source, links: links, navigator: navigator, edges: edges, blockSource: blockSource)
    }
}

// MARK: 0.2.0 environment

private struct MarkdownArtworkProviderKey: EnvironmentKey {
    static let defaultValue: NativeRichProviderHandle? = nil
}

/// Light and dark syntax themes chosen by the host for the views below.
struct MarkdownCodeThemes: Equatable, @unchecked Sendable {
    let light: NativeCodeTheme
    let dark: NativeCodeTheme
}

private struct MarkdownCodeThemesKey: EnvironmentKey {
    static let defaultValue: MarkdownCodeThemes? = nil
}

private struct MarkdownCodeInfoLabelKey: EnvironmentKey {
    static let defaultValue = true
}

/// A host's diagnostic callback for refused presentations.
struct MarkdownRefusalHandler: Sendable {
    let action: @MainActor @Sendable (PreparedNodeID?, String) -> Void
}

private struct MarkdownRefusalHandlerKey: EnvironmentKey {
    static let defaultValue: MarkdownRefusalHandler? = nil
}

extension EnvironmentValues {
    var markdownArtworkProvider: NativeRichProviderHandle? {
        get { self[MarkdownArtworkProviderKey.self] }
        set { self[MarkdownArtworkProviderKey.self] = newValue }
    }

    var markdownCodeThemes: MarkdownCodeThemes? {
        get { self[MarkdownCodeThemesKey.self] }
        set { self[MarkdownCodeThemesKey.self] = newValue }
    }

    var markdownCodeInfoLabel: Bool {
        get { self[MarkdownCodeInfoLabelKey.self] }
        set { self[MarkdownCodeInfoLabelKey.self] = newValue }
    }

    var markdownRefusalHandler: MarkdownRefusalHandler? {
        get { self[MarkdownRefusalHandlerKey.self] }
        set { self[MarkdownRefusalHandlerKey.self] = newValue }
    }
}

extension View {
    /// 0.2.0 (P0-1): the artwork provider for admitted formulas and diagrams
    /// in every Markdown view below (`init(document:)`, `init(block:in:)`,
    /// `init(markdown:)`). A view's own `artwork` argument and
    /// `NativeRichMarkdownView`'s provider take precedence; this provider
    /// takes precedence over the engine catalog. Nil removes it. Keep the
    /// provider instance alive across updates: results are shared by its
    /// ``NativeRichArtifactProvider/artworkIdentity``, or by instance.
    public func markdownArtworkProvider(_ provider: (any NativeRichArtifactProvider)?) -> some View {
        environment(\.markdownArtworkProvider, provider.map(NativeRichProviderHandle.init))
    }

    /// 0.2.0 (P0-7): syntax token themes for code highlighting in the views
    /// below, for both the explicit `NativeCodeHighlightOptions` provider and
    /// the catalog's annotation engine. Build them from the host style's
    /// palette with ``NativeCodeTheme/init(palette:base:)``. The semantic
    /// style still owns the code font, default ink and surface.
    public func markdownCodeThemes(light: NativeCodeTheme, dark: NativeCodeTheme) -> some View {
        environment(\.markdownCodeThemes, MarkdownCodeThemes(light: light, dark: dark))
    }

    /// Shows or hides the info string above fenced code, for example `swift`.
    /// Shown by default. A host that names the language in its own chrome
    /// hides it; the code is still highlighted in that language.
    public func markdownCodeInfoLabel(_ visible: Bool) -> some View {
        environment(\.markdownCodeInfoLabel, visible)
    }

    /// 0.2.0 (P0-6): called when a Markdown view below refuses its input,
    /// with the block of a block view (nil for a whole document) and the
    /// reason. The view itself shows the block's own source (a block-local
    /// refusal) or a compact placeholder (a document-level refusal inside a
    /// block view); the source is never dropped.
    public func onMarkdownRefusal(
        _ action: @escaping @MainActor @Sendable (PreparedNodeID?, String) -> Void) -> some View {
        environment(\.markdownRefusalHandler, MarkdownRefusalHandler(action: action))
    }

    /// Lets the reader select and copy text in the Markdown views below. Off
    /// by default.
    ///
    /// This is the system's own text selection. A selection stays within one
    /// text container: a paragraph, a heading, a table cell or a code block.
    /// List markers, a code block's info string and artwork blocks are not
    /// selectable.
    public func markdownTextSelection(_ enabled: Bool = true) -> some View {
        environment(\.markdownTextSelection, enabled)
    }

    /// Lets the reader select text across all Markdown views below, from one
    /// paragraph into the next and also from one block view into another. Off
    /// by default.
    ///
    /// Apply it to the view that holds the text that belongs together, for
    /// example the stack with a document's block views. The reader drags,
    /// clicks two or three times for a word or a container, extends with
    /// Shift and copies with the Edit menu. Copied text is plain: blocks are
    /// separated by an empty line, list items keep their markers, table cells
    /// are separated by tabs and a formula is its source. A right click
    /// outside the selected text still opens the host's own menu.
    ///
    /// This is a macOS feature. Elsewhere, in a lazy layout and inside a
    /// table that scrolls sideways, the reader gets
    /// ``markdownTextSelection(_:)``.
    public func markdownSharedTextSelection(_ enabled: Bool = true) -> some View {
        modifier(NativeSharedTextSelection(enabled: enabled))
    }

    /// Paints a background behind ranges of the text in the Markdown views
    /// below, for example search hits. Nil removes the marks.
    ///
    /// Search in `PreparedMarkdownDocument.textContainers()` and pass the
    /// hits as marks of that document. Only the background changes: layout,
    /// artwork and highlighted code stay as they are. A view that shows
    /// another revision draws no marks. A mark that touches a drawn formula
    /// is painted behind the whole formula; one inside a drawn stand-alone
    /// image is not shown.
    public func markdownTextMarks(_ marks: MarkdownTextMarks?,
                                  colors: MarkdownTextMarkColors = .init()) -> some View {
        environment(\.markdownTextMarks, marks.map { MarkdownTextMarksRequest(marks: $0, colors: colors) })
    }

    /// 0.2.0 (P0-5): reports the view's height in points whenever it
    /// changes, for example when artwork arrives and an inline formula
    /// grows. A prepared document or block view lays out synchronously in
    /// the update that learns its width, so the first committed frame with
    /// a known width already has its final height for the content bound so
    /// far; before the width is known it is 0 points high.
    public func onMarkdownBlockHeightChange(
        _ action: @escaping @MainActor @Sendable (Double) -> Void) -> some View {
        onGeometryChange(for: Double.self) { proxy in
            Double(proxy.size.height)
        } action: { height in
            action(height)
        }
    }
}

extension NativeCodeTheme {
    /// 0.2.0 (P0-7): the token colours and traits of `palette` on the
    /// foreground and background of `base`.
    public init(palette: CodeTokenPalette, base: NativeCodeTheme) {
        var scopes: [String: NativeCodeScopeStyle] = [:]
        for (scope, style) in palette.scopes {
            scopes[scope] = NativeCodeScopeStyle(color: style.color.map(nativePaintColor),
                bold: style.bold, italic: style.italic)
        }
        self.init(foreground: base.foreground, background: base.background, scopes: scopes)
    }
}

// MARK: Performance review P1-1

extension MarkdownView {
    /// Builds, off the main actor, everything that the views of `document`
    /// share: the display projection, the semantic plan for this style,
    /// colour scheme and adjustments, and its occurrence and accessibility
    /// indexes. Call it after preparing a new revision and before handing
    /// the revision to the views (for example before
    /// `MarkdownDocumentModel.update(to:)`): the views then find all of it
    /// in the shared store and only lay out the blocks that changed.
    ///
    /// Pass the same `style`, `adjustments` and `admission` as the views
    /// (nil uses the embedded canonical default, like the views). Without
    /// prewarming the views build the same values on the main actor.
    public static func prewarm(_ document: PreparedMarkdownDocument,
                               style: SemanticStyleSnapshot? = nil,
                               colorScheme: ColorScheme,
                               adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
                               admission: SpecialContentAdmission = .standard) async {
        guard let style = try? style ?? SemanticStyleSnapshot.canonicalDefault(),
              let selection = try? SemanticStyleSelection(snapshot: style,
                  mode: colorScheme == .dark ? .dark : .light, adjustments: adjustments) else { return }
        let key = SemanticPlanKey(revision: document.revision, style: style, adjustments: adjustments,
            mode: selection.mode, admission: admission)
        let store = SemanticPlanStore.shared
        guard !store.contains(key) else { return }
        let built = await Task.detached(priority: .userInitiated) {
            NativeSemanticSignposts.interval("Prewarm") {
                SemanticPrewarmedPlan.build(document, selection: selection, admission: admission)
            }
        }.value
        guard let built else { return }
        store.insert(display: built.display)
        store.insert(SemanticSharedPlan(key: key, prewarmed: built))
    }
}
