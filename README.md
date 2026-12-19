# SwiftUI-MD

A document-oriented, native SwiftUI Markdown rendering package. GFM semantics are owned by SwiftGFM; rendering is a derived, immutable projection. No WebView, HTML DOM, editor state, document mutation or custom rendered-text selection engine.

**Status: 0.3.0.** See the [CHANGELOG](CHANGELOG.md). Main contains:

- the semantic native renderer (the View Markdown resolved theme, with an embedded canonical default; `markdownV2` only);
- tables, lists, quotes, code, endnotes and images;
- host-authorized links, with accessibility and localized navigation;
- prepared-document and block views for editors, with per-block identity across revisions;
- the optional diagram (Swift-Diagrams: Mermaid, Vega-Lite, ECharts, AntV G2, Graphviz, PlantUML), Swift Math Engine and highlighting engines as products of this package (KaTeX stays a local adapter until its retirement);
- a cross-renderer comparison against View Markdown (NR09D/NR09E).

See the [audit and completion plan](Docs/NR10-AUDIT-2026-12-09.md), the [0.2.0 Edit-view contracts](Docs/V020-EDIT-VIEW-CONTRACTS.md) and the [ROADMAP](Docs/ROADMAP.md).

## Installation

Add the package by URL. Every library is a product of this one package:

```swift
.package(url: "https://github.com/ThorFuchs/SwiftUI-MD.git", from: "0.4.0"),
// in a target:
.product(name: "SwiftUIMD", package: "SwiftUI-MD"),
.product(name: "SwiftUIMDDiagrams", package: "SwiftUI-MD"),   // diagram artwork (Swift-Diagrams)
.product(name: "SwiftUIMDMath", package: "SwiftUI-MD"),       // Swift Math Engine artwork
.product(name: "SwiftUIMDHighlight", package: "SwiftUI-MD"),  // Swift-Highlight analysis
```

| Product | Package trait | Dependency | Platforms |
|---|---|---|---|
| `SwiftUIMDCore` | — | Swift-GFM ≥ 1.3.0 < 2.0.0 | Linux, macOS 15, iOS 18 |
| `SwiftUIMD` | — | — | macOS 15, iOS 18 |
| `SwiftUIMDHighlight` | `Highlighting` | Swift-Highlight ≥ 1.1.0 < 2.0.0 | Linux, macOS 15, iOS 18 |
| `SwiftUIMDDiagrams` | `Diagrams` | Swift-Diagrams 0.3.x (≥ 0.3.0) | macOS 15, iOS 18 |
| `SwiftUIMDMath` | `Math` | Swift-Math-Engine 1.0.x (≥ 1.0.1) | macOS 15, iOS 18 |
| `SwiftUIMDDocumentStyles` | — | Swift-DocStudio 0.8.x (≥ 0.8.0) | Linux, macOS 15, iOS 18 |

All three traits are on by default. A host that wants fewer engines lists the traits it wants, for example `.package(url: …, from: "0.4.0", traits: ["Highlighting"])`; the code of a disabled trait is not compiled and its dependency is not fetched. The visible renderer and the semantic IR stay WebKit/HTML-free; only `SwiftUIMDDiagrams` uses offscreen producers (Swift-Mermaid's WebKit host; the chart engines run in JavaScriptCore). By owner decision (2026-12-10) Swift-KaTeX is not in this package's graph: the transitional KaTeX + Mermaid `LegacyRichProvider` stays in the local `Adapters/SwiftUIMDRich` package until KaTeX is retired. A host that already depends on Swift-KaTeX registers its own KaTeX provider (see below).

## Portable preparation

```swift
import SwiftUIMDCore

let document = try MarkdownPreparer().prepare("# Hello\n\n**Native** Markdown.")
```

Consumers can also prepare an existing SwiftGFM parse through `prepare(parsed:)`. The whole document supplies context. Raw source is retained; backend source positions are not editable byte ranges.

## Native document presentation (Apple platforms)

```swift
import SwiftUIMD

MarkdownView(markdown: source)
// In a host ScrollView, opt in to lazy top-level blocks for large documents:
MarkdownView(markdown: source, style: hostSnapshot, layout: .lazy)
```

Without `style:` the view uses the embedded, donor-verified canonical default resolved-wire snapshot; a host passes a validated `SemanticStyleSnapshot` instead. A markdownV1 snapshot is refused explicitly and shown as a visible failure. The source-driven view owns a persistent session for its SwiftUI identity. Exact UTF-8 and parser profile drive bounded portable preparation; semantic style, color scheme and width drive native preparation. The host owns the scroll container. No parsing or compilation in body.

The host owns outer paper/padding and scroll. Links stay inert unless a host `NativeLinkAuthority` admits them; unadmitted images retain literal fallback. Raw markup and unsupported blocks get visible fallback. Tables use native SwiftUI Grid, with horizontal scrolling when the intrinsic grid does not fit. No rich fence execution or renderer-owned document selection.

## Editors: a stack of block views (0.2.0)

An editor that shows one row per top-level block prepares the document after every edit (off the main actor), adopts it in a `MarkdownDocumentModel` and renders each row with `MarkdownView(block:in:)`. The model gives every row a stable `MarkdownBlockID`: unchanged, moved and edited blocks keep their row, so SwiftUI keeps their views and they keep their presentation without new work. Never use `ForEach(document.blocks)` for an editor: `PreparedBlock.id` belongs to one revision, so every edit would rebuild every row.

```swift
import SwiftUIMD
import SwiftUIMDDiagrams

// Formulas from the host's own KaTeX provider, diagrams from Swift-Diagrams.
let engines = try MarkdownEngineCatalog.none
    .adding(MarkdownArtworkEngineRegistration(identity: "app-katex/pdf-1",
        kinds: [.mathInline, .mathDisplay], concurrencyLimit: 2) { HostKaTeXProvider() }!)
    .adding(.diagrams)

// After each edit: model.update(to: try MarkdownPreparer().prepare(text))
ForEach(model.rows) { row in
    MarkdownView(block: row.block, in: model.document, style: style, edges: .documentFlow)
        .onMarkdownBlockHeightChange { height in rowHeights[row.id] = height }
}
.markdownEngineCatalog(engines)
.markdownSpecialContentAdmission(.standardWithDiagrams)  // mermaid, vega-lite, echarts, g2, dot, graphviz, plantuml fences
.onMarkdownRefusal { block, reason in log(block, reason) }
```

`HostKaTeXProvider` is the host's `NativeRichArtifactProvider` over Swift-KaTeX: it renders `request.content.source` with `fontSize: request.mathPointSize` and `color: request.inkHex`, and returns a `NativeRichPDF`. A single provider for every kind can instead be passed as `artwork:` (or `markdownArtworkProvider(_:)`); it then takes precedence over the catalog for all kinds.

- `PreparedBlock.contentKey` identifies what a block renders across revisions; a block view whose key and inputs are unchanged keeps its layout and artwork without any new work.
- Artwork is cached process-wide by content (engine identity, kind, exact UTF-8, appearance, point size, ink) and bound synchronously, so an edit never flashes a formula's source. Busy engines are retried.
- Plan, display projection and bindings are made once per revision; budgets (32 artworks, images and code blocks, 128 attachments) apply per block view.
- `edges: .documentFlow` (or `PreparedMarkdownDocument.gap(before:style:mode:adjustments:)`) keeps the document's block spacing in a host stack.
- A refused block view shows its own block's source, never the document.
- Artwork takes the role's ink and size from the style; `CodeTokenPalette` and `markdownCodeThemes(light:dark:)` carry code colours with the style.

See [Docs/V020-EDIT-VIEW-CONTRACTS.md](Docs/V020-EDIT-VIEW-CONTRACTS.md).

## Public API (NR10.2)

Only the host API is public: the views (`MarkdownView`, `NativeRichMarkdownView`), preparation (`MarkdownPreparer`, `PreparedMarkdownDocument`, `PreparedDisplayDocument`, `MarkdownPreparationCache`), style (`SemanticStyleSnapshot`, `SemanticStyleSelection`, `SemanticStyleContract`), link and navigation authorities, and the inputs of host-supplied providers (images, rich artwork, code highlighting). Composition plans, native preparations, measurement and drawing are `package` declarations: they can change without breaking hosts. The exact public surface is recorded in `Docs/API/` and checked by CI.

## Optional rich artwork (NR07A)

`Adapters/SwiftUIMDRich` is an explicit Apple-only, Swift 6.4 local package (not resolvable by URL). It requires compatible Swift-KaTeX 0.2.1 and Swift-Mermaid 0.4 releases, using their local offscreen WebKit hosts to prepare PDFs; the visible renderer stays WebKit-free. Diagrams alone are the root product `SwiftUIMDDiagrams` (trait `Diagrams`). Pass its `LegacyRichProvider` as `artwork:` to `MarkdownView(document:)` or `MarkdownView(block:in:)`, or use `NativeRichMarkdownView(markdown:provider:)`, which renders actual `math` and `mermaid` fences via native PDF drawing. Pending/failed blocks retain source. NR07B.2 opts into typed dollar math in NativeRichMarkdownView; inline formulas use the baseline-aware TextRenderer. Ordinary MarkdownView and MarkdownPreparer default to disabled math recognition. Pending/failed formulas retain delimited source. No extra Markdown parser.

See the [adapter README](Adapters/SwiftUIMDRich/README.md).

On macOS:
```sh
swift run SwiftUIMDSpecimen
```

- [Architecture and scope](Docs/NR00-ARCHITECTURE.md)
- [AST-to-IR contract](Docs/NR01-SEMANTIC-CONTRACT.md)
- [Native inline contract](Docs/NR02-NATIVE-INLINE-TEXT.md)
- [Standard block contract](Docs/NR03-NATIVE-BLOCK-RENDERING.md)
- [Compound block contract](Docs/NR04-NATIVE-COMPOUND-BLOCKS.md)
- [Preparation lifecycle contract](Docs/NR05-PREPARATION-LIFECYCLE.md)
- [Attachment layout contract](Docs/NR06-NATIVE-ATTACHMENTS.md)
- [Transitional rich artwork](Docs/NR07A-TRANSITIONAL-RICH-ARTIFACTS.md)
- [Source-driven math contract](Docs/NR07B2-SOURCE-DRIVEN-MATH.md)
- [Wave plan](Docs/ROADMAP.md)

Swift tools 6.4+ (Swift 6 language mode); SwiftGFM requires the compatible release range starting at the published 1.3.0 (typed AST, table mathematics and exact UTF-8 block ranges). Qualification retains exact resolved release, tag and checkout receipts. Declared Apple deployment floors: macOS 15 and iOS/iPadOS 18; the root test suites run on actual macOS 15 and an iOS 18.6 simulator for every pull request (NR10.3), while rich rendering on the minimum OS is not yet qualified. See [platform policy](Docs/PLATFORM-POLICY.md). Run `swift test` with GitHub dependency access. Linux qualifies portable tests; macOS additionally builds/tests native views and the specimen. Other Apple platform qualification remains open. Apache-2.0. Textual 0.5.0 is an architectural reference only, not a dependency or source donor.

## Optional native syntax highlighting (NR08A/B)

The `SwiftUIMDHighlight` product (trait `Highlighting`; tests in the
[harness](Adapters/SwiftUIMDHighlight/README.md)) uses Swift-Highlight 1.1.0.
Keep the analyzer instance in host state:

```swift
import SwiftUI
import SwiftUIMD
import SwiftUIMDHighlight

@MainActor
struct Reader: View {
    let source: String
    @State private var analyzer = CodeHighlightPreparation()

    var body: some View {
        ScrollView {
            MarkdownView(markdown: source, codeHighlighting: .init(provider: analyzer))
        }
    }
}
```

The same optional parameter is available on NativeRichMarkdownView. Omit
it to retain the original literal code path. NativeCodeTheme is independent
of analysis and supplies explicit foreground/background and scope styles.
Completed analysis is reused on theme/style changes; width is a layout
input only. No analysis in body. Block views analyse their own block and
cache runs per code block. See the [NR08B contract](Docs/NR08B-NATIVE-CODE-RENDERING.md).


## Optional host-admitted images and diagrams (NR08C)

Supply decoded PNG/JPEG artwork from bytes explicitly admitted by the host.
The catalog is bound to the exact Markdown source and opaque, parser-provided
image destination keys. No built-in URL/file/network loading. For example,
prepare these values outside view body:

```swift
import SwiftUIMD
import SwiftUIMDCore

let artwork = try NativeRasterImage(data: admittedPNGBytes)
let key = MarkdownImageResourceKey("assets/cover.png")!
let resources = NativeImageResources(source: source, images: [key: artwork])
// In the host view:
MarkdownView(markdown: source)
    .nativeImageResources(resources)
    .nativeDiagramLayout(.naturalWidth)
```

The same modifiers work on NativeRichMarkdownView. Single unlinked image
paragraphs fit the available width without enlargement; inline images use
NR06's measured TextRenderer attachment. Missing/refused images stay literal;
image and math attachments compose in one native text sequence. Mermaid vector
PDFs default to fit; naturalWidth keeps intrinsic dimensions and uses native
horizontal overflow scrolling. Table-cell images, animated images, SVG,
resource fetching and interactive zoom are not part of this slice. See
[NR08C contract](Docs/NR08C-IMAGES-AND-DIAGRAMS.md).

## Integrated rich-document consumer (NR08D)

The qualification-only local package at `Qualification/NR08D` consumes both existing optional adapters in one SwiftUI document. It includes an authored fixture, an integrated specimen with live controls, and real-provider session/visual regression tests. It is not a new production package or dependency. See [NR08D contract](Docs/NR08D-INTEGRATED-RICH-DOCUMENTS.md).

```sh
swift run --package-path Qualification/NR08D SwiftUIMDIntegratedSpecimen
swift test --package-path Qualification/NR08D
```

## Canonical semantic style intake (NR09A)

View Markdown remains the owner of `ResolvedDocumentTheme` and resource resolution. `SemanticStyleSnapshot(encodedTheme:)` admits its versioned resolved JSON values, without app dependencies, CSS, arbitrary fonts or a second theme resolver. `SemanticStyleSelection` keeps window-local mode and reading adjustments separate. Native projection is NR09B, not yet claimed. See [NR09A contract](Docs/NR09A-SEMANTIC-STYLE-CONTRACT.md).
