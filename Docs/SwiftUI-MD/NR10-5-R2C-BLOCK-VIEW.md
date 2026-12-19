# NR10.5 R2c — block view, immediate display and budget test

Status: third and last part of slice R2 (prepared-input views) of
[NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md) §5.2,
after [R2a](NR10-5-R2A-CONTENT-REVISION.md) (content-derived revision) and
[R2b](NR10-5-R2B-PREPARED-DOCUMENT-VIEW.md) (`MarkdownView(document:)`,
shared plan store).

## 1. Change

### Public API

```swift
MarkdownView(block: PreparedBlock, in document: PreparedMarkdownDocument,
             style: SemanticStyleSnapshot? = nil,
             adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
             codeHighlighting: NativeCodeHighlightOptions? = nil,
             links: (any NativeLinkAuthority)? = nil,
             navigator: (any NativeDocumentNavigator)? = nil)
```

- Renders one top-level block of a prepared document. A host can split a
  long document into many views, for example rows of a `LazyVStack`.
- The view keeps the document's context: revision, endnote numbering and
  reference definitions. The semantic plan is the whole document's plan,
  shared with every other view of it through the plan store (R2b).
- A block that is not a top-level block of the document is refused
  visibly ("The block is not a top-level block of this prepared
  document."). The refusal view shows the document source; block byte
  ranges are never inferred from backend positions (AGENTS.md).
- There is no `layout` parameter: one block has nothing to lay out lazily.

### Native preparation of one block

- `NativeSemanticSequenceRenderer.prepare` takes an optional root block.
  The root sequence then admits exactly that block; its children
  (quotes, lists, endnote bodies) are prepared as usual. Sibling blocks
  are neither measured nor prepared.
- Root edges stay host-owned (NR09E), so one block has no edge spacing.
- The session binds only occurrences inside the block (path prefix of the
  block's `PreparedNodeID`): inline image and artwork attachments, and the
  rich artwork batch. The rich budget (`maximumOccurrences`) counts the
  block's own occurrences.

### Immediate display

- `NativeSemanticDocumentSession.present` runs the synchronous part of the
  pipeline for a prepared document: display projection, plan, image
  catalog, links, notes and the native preparation. It publishes a ready
  presentation without awaiting anything.
- The view calls it from `onChange(of: inputs, initial: true)`, so in the
  update that learns or changes the container width, never in the body.
- `load` (from `.task`) then continues the same generation with the
  asynchronous steps only: highlight analysis and rich artwork. Until
  artwork arrives, special content shows its readable source.
- A prepared document never shows the "Preparing document" placeholder.
  Before the container width is known it draws nothing (zero height).
  Source requests (`MarkdownView(markdown:)`) keep the asynchronous path
  and the placeholder.

## 2. Tests

Two native tests (macOS), inventory 102 → 104:

- `nr105BlockViewsPresentImmediatelyWithDocumentContext`:
  - a document with heading, paragraph with an endnote reference, list and
    endnote; every top-level block gets its own session;
  - each block view is ready synchronously after `present`, its root
    sequence holds exactly its block, and it made one native preparation
    and no plan;
  - the whole-document view and all block views share one plan;
  - without a width nothing is prepared; a block of another document is
    refused with the explicit reason.
- `nr105HundredsOfBlockViewsStayWithinBudget` (the budget test of §5.2),
  300 one-block views of one 300-paragraph document with an inline formula
  each:
  - no parse in any view (shared cache: zero parse attempts);
  - one plan build, 299 hits;
  - each view is ready before its artwork, renders only its own
    occurrence (300 render calls in total, not 300 × 300) and makes exactly
    two native preparations of its own block (first layout, then with its
    artwork bound).

## 3. Verification

- Linux (Swift 6.4.3): Core tests and the Core public API check are
  unchanged by this slice. The SwiftUI target does not build on Linux.
- The native tests, the SwiftUIMD public API check and DocC run in CI on
  macOS (xcode-27, macOS 15 runtime) and the iOS 18 simulator runtime.

## 4. Limitations

- "One engine instance per engine" and "shared artwork across views" from
  the §5.2 budget list need the lazy engine host and its engine-identity
  cache, which are R3. Today each view's session renders its own
  occurrences through the host-supplied provider; identical formulas in
  different blocks render once per block.
- Image catalog, link admission and endnote navigation are still prepared
  per view for the whole document (synchronous, no decoding, no I/O).
  Sharing them across views is part of R3's stores.
- Highlight analysis runs per view over the whole document, as before.
- Immediate display relies on SwiftUI running `onChange` actions before
  the frame is committed. Without a known width a view draws nothing; a
  pixel test of the first frame is not part of this slice.
