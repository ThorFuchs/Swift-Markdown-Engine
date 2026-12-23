# Changelog

All notable changes to SwiftUI-MD. The project follows [Semantic Versioning](https://semver.org);
before 1.0.0 a minor version may contain source-breaking changes, which are listed here.

## Unreleased

### Reader text (issue 20)

- `View.markdownTextSelection(_:)`: opt-in system text selection within a
  paragraph, heading, table cell or code block. Off by default.
- `View.markdownSharedTextSelection(_:)` (macOS): one selection across all
  Markdown views below, from one paragraph or block view into the next. Copied
  text is plain and keeps list markers, table cells and formula sources.
  Elsewhere it is `markdownTextSelection(_:)`.
- `View.markdownTextMarks(_:colors:)` paints host-supplied marks, for example
  search hits, behind the shown text without a new layout. The portable part
  is in `SwiftUIMDCore`: `PreparedMarkdownDocument.textContainers()` lists the
  shown texts in reading order, `MarkdownTextMark` and `MarkdownTextMarks`
  address ranges in them.

### Code

- `View.markdownCodeInfoLabel(_:)` hides the info string above fenced code for
  hosts that show the language themselves. Highlighting is unchanged.

### Block editor (ADR ED-02)

- Read-along: `MarkdownBlockEditorModel.highlightedSourceRange` (UTF-8 bytes) marks the first overlapping block (`highlightedBlock`) and scrolls to it, never the block being edited, without changing focus, selection or source. Fill via `.markdownBlockReadAlongTint(_:)`.
- New portable product `SwiftUIMDEditorCore` (Linux too): the editor's
  structural responder `BlockNavigator` with the modes block, content and
  select, focus and anchor range, the two navigation policies (semantic, the
  default, and continuous caret), the key bindings `BlockKeymap` (optional
  Expert Keys j/k/i/v) and `MarkdownBlockEditorModel`, which moved here from
  `SwiftUIMDEditor` (re-exported there).
- Leaving a block no longer waits: its edit is applied in the background, in
  order, with the windowed re-preparation; the row shows the draft until
  then. A failed edit keeps its draft in the editor
  (`MarkdownBlockEditorError`).
- `MarkdownBlockEditor` owns its scroll view, scrolls the focus into view,
  shows focus and range in the mode colors (teal, accent, purple) and takes
  the keyboard in the block and select modes. The host's source editor gets a
  `MarkdownBlockEditorInput` (text, caret request, `crossEdge`, `leave`).
  Inactive blocks show their source by default (`MarkdownSourcePlaceholder`);
  `MarkdownRenderedBlock` renders them.

- Structural commands (D03) as explicit source edits that keep every other
  byte: insert a new block after or before (Command+Return,
  Shift+Command+Return; Expert Keys o/O), delete (Delete), move
  (Option+Up/Down), duplicate (Command+D), copy, cut and paste whole blocks.
- New blocks start as UI-only insertion slots (`BlockInsertionSlot`): an
  empty slot disappears without an edit. A new slot opens the block launcher
  (mnemonics T L A C I P H D); typing `/` into an empty slot opens the slash
  palette (`BlockPalette`, `BlockTemplate`). Up/Down select, Return chooses,
  Escape keeps the typed text.
- Semantic zoom (`BlockZoom`): Option+Command+Down shows the focused
  heading's section alone; Option+Command+Up (or Escape) shows the section's
  outline, then the parent section's. In the outline every heading stands for
  its section: Return opens it, and delete, move and duplicate act on whole
  sections. A breadcrumb bar leads back. Zooming never edits source.

### Breaking changes

- `MarkdownBlockEditor` is generic over its placeholder and no longer sits
  in a host scroll view. `init(_:style:editor:)` keeps rendering inactive
  blocks. `MarkdownBlockEditorModel.commit()` focuses the left block (block
  mode) and `lastError` is a `MarkdownBlockEditorError`.

### Diagrams

- Diagrams in the document's style (imported from SwiftUI-MD PR 61): `DiagramDocumentStyle` (light and dark
  `DiagramStyle` from a DocumentStyles `ResolvedTheme`: the `diagram` role's
  font, size in points, ink and background, rule color for lines, accent, palette),
  `DiagramArtworkProvider(documentStyle:)` and
  `MarkdownArtworkEngineRegistration.diagrams(style:)`; the style is part of
  the artwork identity. In the engine the style reaches Swift-Diagram-Engine's
  `DiagramRequest.style` (DiagramKit 0.3.1), not Swift-Diagrams 0.4.

## 0.4.0 (2026-12-18)

### Added

- `SwiftUIMDDocumentStyles` (portable): DocumentStyles from
  [Swift-DocStudio](https://github.com/ThorFuchs/Swift-DocStudio) 0.8 is the
  one semantic stylesheet of every view. `DocumentStylesBridge.snapshot(_:)`
  turns a `ResolvedTheme`, document overrides included, into the native
  `SemanticStyleSnapshot`; `RichContentStyle` gives math, diagram and image
  artwork the same theme's font, ink, palette and spacing, keyed by
  `styleIdentity` and mode.
- `SemanticStyleContract.ResolvedSemanticStyle.fontFamily`: a font family by
  name (such as Literata) with the vocabulary font as its fallback; the
  native font plan prefers it when installed.
- Root dependency: Swift-DocStudio, minor-compatible from 0.8.0.

### Changed

- Swift Math Engine 1.0.1 (stable): `SwiftUIMDMath` catches its one failure
  type `FormulaFailure` (1.0.0-rc.3 replaced `RenderFailure`) and pins
  `1.0.1..<1.1.0`. 0.3.0 resolved 1.0.1 within `1.0.0-rc.1..<1.1.0` and then
  failed to compile. The NR01 exception for release candidates ends; CI
  admits only stable releases again.

## 0.3.0 (2026-12-16)

### Breaking changes

- `SwiftUIMDMermaid` is replaced by `SwiftUIMDDiagrams` (same trait,
  `Diagrams`). It renders every engine of
  [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) 0.3.x:
  Mermaid, Vega-Lite and ECharts, and AntV G2, Graphviz and PlantUML on macOS
  and iOS. Replace
  `MarkdownArtworkEngineRegistration.mermaidDiagrams` with `.diagrams` and
  `MermaidDiagramProvider` with `DiagramArtworkProvider`.
- The root no longer depends on Swift-Mermaid directly; Swift-Diagrams brings
  Swift-Mermaid 0.4.1. The local rich adapter moves to Swift-Mermaid 0.4 too and
  no longer enables a root trait.

### Added

- `SpecialContentKind.diagram(_:)`: one `diagram.<language>` kind per diagram
  language (`diagram.mermaid` is the existing `.mermaid`).
- `SpecialContentAdmission.addingDiagramFences(_:)` and
  `.standardWithDiagrams`: the `mermaid`, `vega-lite`, `echarts`, `g2`,
  `dot`, `graphviz` and `plantuml` fences, matched exactly like every fence.
- `Adapters/SwiftUIMDDiagrams`: test harness with real engine output, and
  `Scripts/verify-diagrams.py` for release custody of Swift-Diagrams and its
  engines.

## 0.2.0

The contracts that View Markdown's Edit view needs: a host-owned stack of
`MarkdownView(block:in:)` rows over a document that is prepared again after
every edit. Details: [Docs/V020-EDIT-VIEW-CONTRACTS.md](Docs/V020-EDIT-VIEW-CONTRACTS.md).

### Packaging

- Swift Math Engine moved from 0.1 (its tags were withdrawn upstream) to
  1.0: `SwiftUIMDMath` renders through `FormulaRenderer` with STIX Two PDF
  output and pins `1.0.0-rc.1..<1.1.0`. Admitting the release candidate is a
  named NR01 exception that ends when 1.0.0 ships. The provider identity is
  now `swift-math-engine-1.0/tex-stix-two-pdf-1`.

- The optional engines are products of the root package, so a host resolves
  them by URL: `SwiftUIMDMermaid` (trait `Diagrams`: Swift-Mermaid 0.1.x, with
  the Mermaid-only `MermaidDiagramProvider` and `.mermaidDiagrams`),
  `SwiftUIMDMath` (trait `Math`: Swift-Math-Engine 0.1.x) and
  `SwiftUIMDHighlight` (trait `Highlighting`: Swift-Highlight 1.x). All traits
  are on by default; a disabled trait's code is not compiled and its dependency
  is not fetched. `Adapters/SwiftUIMDMath` and `Adapters/SwiftUIMDHighlight`
  are now test harnesses.
- Owner decision 2026-12-10: Swift-KaTeX is not in the root package's graph.
  The transitional KaTeX + Mermaid `LegacyRichProvider` stays in the local
  `Adapters/SwiftUIMDRich` package (not resolvable by URL) until KaTeX is
  retired; `.mermaidDiagrams` moved to `SwiftUIMDMermaid` with the identity
  `mermaid-0.1/pdf-profile-1`.
- Swift-GFM 1.3.0 or later (< 2.0.0) is required for exact UTF-8 block ranges.
  This also repairs the cross-scope custody check, which failed once 1.3.0 was
  released while the root lock still held 1.2.0.

### Editor performance

- `MarkdownDocumentModel` gives top-level blocks row identities that survive
  revisions (`ForEach(model.rows)`); unchanged blocks keep their prepared
  presentation.
- `MarkdownPreparer.prepare(_:applyingTo:)` re-prepares a document after a
  `MarkdownSourceEdit`. Where it is provably identical, only a window of
  top-level blocks around the edit is parsed; otherwise the whole document.
- `layout: .lazy` with a prepared document lays out each top-level block
  only when its row first appears (rows share one semantic plan).
- New product `SwiftUIMDEditor`: `MarkdownBlockEditor` and
  `MarkdownBlockEditorModel`. The active block is plain source in a
  host-supplied editor (for example Swift-Highlight's `CodeEditor`); it is
  rendered only when the block is left.
- `MarkdownView.prewarm(_:…)` builds a revision's shared plan off the main
  actor; identical inputs share native layouts across views.
- Memoized font metrics, PDF artwork decoded once, coalesced artwork
  publication, SHA-256 via CryptoKit on Apple platforms, O(1) LRU engine
  caches and signposts for plan, display and layout.

### Prepared and block views

- `MarkdownView(document:…)` and `MarkdownView(block:in:…)` take
  `artwork: (any NativeRichArtifactProvider)?` and `mathPointSize: Double?`.
  `View.markdownArtworkProvider(_:)` sets a provider for every view below.
  Precedence: the view's own provider, the environment's, the engine catalog.
- Every artwork provider runs through the process-wide engine host. Results
  are cached by `NativeRichArtifactProvider.artworkIdentity` (new, default per
  instance) and the exact request (kind, UTF-8, appearance, point size, ink),
  never by the document revision: 512 artworks / 64 MiB, shared by all views.
  A presentation binds cached artwork synchronously; identical in-flight
  requests are coalesced; `RichArtifactError.busy` is retried with a short
  backoff and never recorded as a failure.
- `PreparedBlock.contentKey` (`BlockContentKey`): a digest of the block's exact
  source bytes, kind, prepared content (with resolved link and image
  destinations) and endnote context, plus configuration and math profile.
  A block view whose key and inputs are unchanged keeps its presentation for a
  new revision (no layout, no requests); link activations reach the current
  revision's occurrence.
- Shared per-revision work: the display projection, the plan, occurrence
  indexes, accessibility maps and link/endnote bindings are made once per
  revision. Block views have their own budgets (32 artworks, 32 images, 32
  code blocks, 128 attachments) and analyse code per block; highlight runs are
  cached per code block by (engine, language, exact source) and bound
  synchronously.
- `MarkdownBlockEdges` (`.hostOwned`, `.documentFlow`) on `MarkdownView(block:in:)`
  and `PreparedMarkdownDocument.gap(before:style:mode:adjustments:)` give a
  host stack the document's collapsed block spacing.
  `View.onMarkdownBlockHeightChange(_:)` reports height changes.
- A refused block view shows its own block's source (`fallbackSource:` or the
  block's UTF-8 range), never the document; a document-level refusal is a
  compact placeholder. `View.onMarkdownRefusal(_:)` reports block and reason.

### Style

- `RichArtifactRequest.foreground` carries the role's ink; the views derive
  the artwork size and ink from the style snapshot (the role's size, for
  example `math.inline`) instead of black/white and 18 pt. The KaTeX and Swift
  Math Engine adapters draw in that ink.
- `CodeTokenPalette` (portable), `NativeCodeTheme(palette:base:)` and
  `View.markdownCodeThemes(light:dark:)` let code token colours travel with a
  host style.
- The `markdownV2` admission of `SemanticStyleSnapshot` is unchanged and stays
  stable through 0.2.x.

### Prepared IR

- `PreparedBlock.utf8Range`, `PreparedInline.utf8Range` and
  `PreparedFormula.utf8Range` pass Swift-GFM 1.3.0 byte ranges through;
  `PreparedMarkdownDocument.source(of:)` slices a block's exact source and
  `block(withContentKey:)` finds a block by key.
- `PreparedBlock.alert` carries the GitHub alert kind of a top-level block
  quote (rendering as an alert is not part of this release).
- The preparer profile is `swiftuimd.prepared/2`; revisions of identical input
  therefore differ from 0.1.0 (they were never persistent).

### Source compatibility

All changes are additive with defaulted parameters, except:

- `RichArtifactRequest.init(content:appearance:mathPointSize:)` gained a
  defaulted `foreground:` parameter (calls compile unchanged; references to the
  initializer as a function value must add the label).
- `NativeRichArtifactProvider` gained `artworkIdentity` with a default
  implementation.
- A provider's artwork is now requested in the style's ink and size. Providers
  that ignored `appearance` and drew in a fixed colour keep doing so.
- Hosts that consumed `Adapters/SwiftUIMDMath` or `Adapters/SwiftUIMDHighlight`
  by path depend on the root package's products instead;
  `MarkdownArtworkEngineRegistration.mermaidDiagrams` now lives in
  `SwiftUIMDMermaid`.
