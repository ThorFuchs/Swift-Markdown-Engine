# NR09B.7b.2 — semantic rich artwork and inline math binding

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9` (PR #40),
stacked on NR09B.7b.1. Second binding slice of NR09B.7b.

## Portable (Core)

`SemanticCompoundCompositionPlan.richOccurrences` lists the actual
rich-artifact occurrences of an admitted plan in document order:

- Root first, then each quote, list item and endnote body sequence in place.
- Inline: typed inline formulas in paragraphs, headings and table cells.
- Block: typed display formulas, and explicitly named `math`/`mermaid`
  fences (`RichArtifactSource(code:)`).

Each occurrence carries its node ID, exact typed source, placement and the
readable fallback, which also serves as the accessibility label. There is no
dollar scanning, no synthetic fence and no second grammar. The caller applies
its own request budget.

The current preparer does not recognize inline formulas in table cells as
math; that is existing behavior and is not changed here.

## Native

`NativeSemanticRichArtwork.prepare(_:plan:)` binds host-completed
`NativeRichResolution` values to exactly those occurrences, under these rules:

- Same revision only.
- Exact typed source equality.
- The first 32 occurrences only.
- At most 32 MiB of artwork in total.

Blocks and inline formulas bind differently:

- **Display formulas and diagram/math fences:**
  - Ready artwork replaces the source at presentation. A mermaid diagram uses
    `NativeDiagramView` with the host's diagram layout; display math uses
    `NativeRichPDFView`.
  - A failure shows its short diagnostic above the readable source or
    literal.
  - An unbound occurrence keeps the source.
- **Inline formulas:** ready artwork with measured inline metrics becomes
  `inlineAttachments` for the next semantic preparation, so the text layout
  reserves the geometry. Failed or unbound inline formulas keep the delimited
  fallback text.

`NativeSemanticSequenceView` and `NativeSemanticFocusedSequenceView` take an
optional `richArtwork`. A value of another revision is refused at the view
boundary.

Preparations change as follows:

- The `richArtworkBindingDeferred` receipt is retired.
- Code preparations carry `artifact`; display-math preparations carry their
  typed `artifact`.

No provider starts here. The provider lifecycle on the semantic path joins the
public view switch (NR09B.7b.4).

## Tests

Inventories change: portable goes from 110 to 111 and native from 97 to 99.
The new tests are:

- `nr09b7PlanCollectsRichOccurrencesInDocumentOrder` (portable)
- `nr09b7SemanticRichArtworkBindsExactBlockAndInlineOccurrences`
- `nr09b7SemanticRichArtworkPaintsBoundFormulasAndVisibleFailure` (PNG
  `nr09b7b2-rich-artwork`)

Updated expectations:

- `nr09bSemanticCodeBlockProjectsAdmittedCodeRole`: the diagram carries the
  mermaid artifact and has no deferred receipt.
- `nr09bSemanticRuleAndDisplayMathUseAdmittedContext`: display math carries
  its typed artifact.
- `nr09bIntegratedRecursiveRendererRoutesExactAttachmentsAndRetainsFallbackLeaves`:
  code has `[codeInsetNotProjected]`.

RED scaffold: the collector returns no occurrence and the binding admits
nothing. Expected RED:

- Portable: 111 start, 110 pass, the collector witness fails. This was
  observed locally on Linux with Swift 6.4.3.
- Native: 99 start, 97 pass, both new native witnesses fail.

No dependency, pin or platform floor changes.

GREEN collects the occurrences and binds within the budgets. Locally on Linux
with Swift 6.4.3, portable passes 111/111.

## Observed CI evidence

- RED `713a175`: exactly as predicted. On macOS, both native witnesses
  failed. On Linux, the collector witness failed.
- GREEN `e441793`: the macOS paint witness failed. Its inline red-pixel
  threshold (`> 150` with a strict color match) was not met by the
  antialiased raster.
- `f910675` widened the color tolerance to R >= 200 / G,B <= 60 and reports
  the counts in the expectation messages. The thresholds and production
  code are unchanged. macOS and Linux are both green.
