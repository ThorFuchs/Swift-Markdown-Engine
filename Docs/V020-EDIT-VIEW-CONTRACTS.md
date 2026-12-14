# 0.2.0 — Edit-view contracts

Status: implemented on `claude/edit-view-api-0-2-0` for View Markdown 1.0's
Edit view. Prepared for the 0.2.0 tag; the owner tags it. Builds on NR10.5
R1–R4 (content kinds, prepared-input views, engine host, engine
conformances) and takes over the packaging part of R5 (traits). It does not
wire a default catalog into `MarkdownView` and does not retire
`NativeRichMarkdownView` (R5/R6 remain open).

The host: View Markdown's Edit view is a block editor. Each top-level block
is one `MarkdownView(block:in:)` row in a host-owned stack. The edited block
becomes a source text view, and leaving it renders it again. The whole
document is prepared again after every edit, so every edit produces a new
revision and new `PreparedNodeID`s.

## Contracts

| | Contract | Where |
|---|---|---|
| P0-1 | `artwork:` and `mathPointSize:` on `MarkdownView(document:)` and `MarkdownView(block:in:)`; `View.markdownArtworkProvider(_:)`. Precedence: view, environment, catalog. | `MarkdownView.swift` |
| P0-2 | Explicit providers run through `MarkdownEngineHost`: content-keyed results (provider `artworkIdentity` + exact request incl. ink), 512 entries / 64 MiB process-wide, synchronous binding in `present()`, coalesced in-flight requests, busy retried (8 times, 20–160 ms backoff) and never recorded. | `MarkdownEngines.swift`, session |
| P0-3 | `PreparedBlock.contentKey`; a block view keeps its presentation for a new revision when its key and every other input are unchanged; links rebase to the current revision. | Core `BlockContentKey.swift`, session `keep(_:)` |
| P0-4 | `SemanticPlanStore` holds display projections and `SemanticSharedPlan`s (occurrence indexes, accessibility maps, link/note bindings, catalog admission). Per-block budgets. Block-scoped highlighting cached per code block. | session, `MarkdownEngines.swift` |
| P0-5 | `MarkdownBlockEdges.documentFlow`, `PreparedMarkdownDocument.gap(before:style:mode:adjustments:)`, `View.onMarkdownBlockHeightChange(_:)`. | Core `BlockFlow.swift`, `MarkdownView.swift` |
| P0-6 | Block-local fallback: `fallbackSource:` or the block's UTF-8 range; compact placeholder for document-level refusals; `View.onMarkdownRefusal(_:)`. | `NativeSemanticSourceView.swift` |
| P0-7 | `RichArtifactRequest.foreground`; size and ink from the occurrence's role; `CodeTokenPalette`, `NativeCodeTheme(palette:base:)`, `View.markdownCodeThemes(light:dark:)`. | Core, adapters |
| P0-8 | Mermaid, math and highlighting are trait-guarded products of the root package (`Diagrams`, `Math`, `Highlighting`); KaTeX stays in the local rich adapter (owner decision); CHANGELOG and README. | `Package.swift` |

### Block content key

SHA-256 (the portable Core digest of R2a) over:

- preparer profile (`swiftuimd.prepared/2`), configuration and math profile;
- the block kind and its exact UTF-8 bytes (Swift-GFM 1.3.0 `byteRange`);
- the prepared content, children by their own keys (linear in the document
  size), including resolved link and image destinations, so a changed
  reference definition changes exactly the blocks that use it;
- endnote context: reference numbers (the producer's resolved literals) and,
  for a definition, its number and backlink count.

Special-content admission and style are not part of the key; they are
presentation inputs and part of the comparison that decides whether a block
view keeps its presentation.

### Keeping a presentation

A block view keeps its presentation for a new revision when:

- its block's content key equals the presented block's;
- style, adjustments, colour mode, width, code theme, highlighter, artwork
  provider and size, link authority, navigator, language, admission, catalog
  and edges are unchanged;
- the image catalog is unchanged, or the block has no images (a
  source-exact catalog changes with every revision);
- no navigator is bound, or the block takes no part in endnotes (anchors and
  backlinks are revision-scoped scroll targets).

The kept presentation still carries the node IDs of the revision in which it
was presented. Link activations are rebased to the current revision before
they reach the authority. Anything not kept is presented again,
synchronously, with cached artwork and code runs, so it does not flash
either.

## Tests

- Core (Linux): `BlockContentKeyTests` (keys stable under edits elsewhere,
  moves, exact bytes, references, endnotes; UTF-8 ranges; alerts; gap;
  rebasing) and two `RichArtifactRequestTests` (ink identity; size and ink
  from the role). 131 → 141.
- Native (macOS): `EditViewContractTests`, eight tests, one per contract area
  (artwork content keys and synchronous binding, busy retry, kept block
  views and link rebase, endnote exception, shared revision work and
  per-block budgets, document-flow gap against the document view, refusals,
  code palette). 113 → 121.

Changed expectations (behaviour, not weakened checks): the rich adapter and
the NR08D integrated qualification now see repeated and revisited formulas
answered by the content-keyed engine host, so `LegacyRichProvider`'s own
cache reports 0 hits instead of 1, 2 or 8; producer calls are unchanged. The
NR08D receipt expects `cacheHits=0`.

Benchmark (`Qualification/V020-Benchmark`, release build, Linux, Swift 6.4.3,
local run): 2.09 MB, 19 359 blocks; prepare 287 ms, prepare after one edit
290 ms, display projection 21 ms, 300 gaps 0.5 ms; 19 358 of 19 359 block
keys unchanged. CI records it on every run; no absolute-time gate.

## Verification

- Core qualification run 48762024215 at `eab23fd`: Linux (Swift 6.4.3) and
  xcode-27 (Xcode 27.2): Core 141, native 122, highlight 7 + 1, witness 18,
  rich adapter 8, integrated 2, math adapter, public API (Core 617 symbols,
  SwiftUIMD baseline), DocC, specimens, iOS Simulator floors, benchmark.
- Minimum-OS runtime matrix run 48777761641 at `eab23fd`: macOS 15 and the
  iOS 18.6 Simulator green.
- R0 trait probe: green on `ae55f62`.

## Coordination with NR10.5

- **Adopted:** the engine host, catalog and annotation engines of R3/R4 are
  the base. Explicit providers became host engines instead of a second path.
- **Taken over from R5:** trait packaging (traits `Diagrams`, `Math`,
  `Highlighting`, default on). Owner decision relayed by the NR10.5 session
  (2026-12-10): the diagram trait carries Mermaid only (new
  `MermaidDiagramProvider`); KaTeX stays out of the root graph. The R5 parts not done here: a default catalog
  in `MarkdownView`, retiring `NativeRichMarkdownView` and the host provider
  path.
- **Repaired on the way:** `main` failed the cross-scope custody check after
  Swift-GFM 1.3.0 was released (root lock 1.2.0, adapters resolving 1.3.0).

## Limitations

- A kept presentation is per view. A recreated row (for example after a
  lazy stack scrolls it out) prepares its layout again; artwork and code runs
  still come from the shared caches, so it does not flash.
- GitHub alerts are recognized and passed through (`PreparedBlock.alert`) but
  rendered as ordinary quotes; style profile V3 is not part of 0.2.0.
- The adapter modules have no API baseline of their own in `Docs/API/`.
- Swift-Mermaid takes only the appearance, not the ink.
- KaTeX is not resolvable by URL from this package. View Markdown registers its own Swift-KaTeX provider in a `MarkdownEngineCatalog` (math kinds) next to `.mermaidDiagrams`.
