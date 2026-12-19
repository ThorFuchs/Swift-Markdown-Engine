# NR09C.2 — Accessibility semantics

Owner decision 2026-12-09 (AGENTS.md, NR09C): headings, list/task markers,
tables, formulas and images get native accessibility semantics.

The acceptance gate of the wave is the owner-run VoiceOver/keyboard review.
The tests here verify the prepared semantics, not VoiceOver output.

## Contract

- **Derived once, at preparation, from the typed plan only.** Nothing is
  inferred from paint, geometry or glyphs. Core provides:
  - `SemanticCompoundCompositionPlan.blockAccessibility`, keyed by block id:
    `heading(level)`, `list(ordered, items, checkedTasks, uncheckedTasks)`,
    `table(rows, columns, headerRows)` and `displayFormula(source)`. It walks
    every entry in document order, including nested quotes, list items and
    endnotes.
  - `SemanticCompoundCompositionPlan.inlineAccessibility`, keyed by run id:
    `formula(source)` and `image(alt)`.
- **Spoken text** lives in one place, `SemanticAccessibilityText`, in English;
  NR09C.3 localizes it. Examples:
  - "List, 3 items, 1 of 2 tasks done"
  - "Numbered list, 1 item"
  - "Table, 3 rows, 2 columns"
  - "Formula, a+b"
  - "Image, chart" (or "Image" without alt text)
  - "Open link, guide"
- **Formulas.** The exact formula literal is conserved in the semantics. Only
  the spoken text is trimmed of surrounding whitespace.
- **Native carriers.** `NativeSemanticSequenceBlock.accessibility` equals the
  plan's value. A single view modifier applies it:
  - Heading: `.isHeader` trait and `.accessibilityHeading(h1…h6)`.
  - List and table: a contained element with a summary label. Cells keep their
    own elements; table header rows keep their existing `.isHeader` trait.
  - Display formula: one element labelled with its spoken formula text, for
    both the artwork and the source fallback.
  - Task markers keep their existing "Checked task"/"Unchecked task" labels.
    Ordered counters stay as readable text; bullets stay hidden.
- **Inline attachments.** Rich math artwork and catalog images are labelled
  from `inlineAccessibility`, for example "Formula, x^2" or "Image, Chart".
- **Standalone images.** This slice fixes a defect: `Image(decorative:)` is
  ignored by accessibility, so the old label was unreachable. The view is now
  one explicit element with a label and the `.isImage` trait.
- **Links where a plain label replaces the text** (attachment paragraphs,
  first-line-indent reservation):
  - `NativeInlineText.linkTargets` holds each admitted link once, computed at
    preparation. Contiguous runs with the same token are merged.
  - Each target becomes a named accessibility action ("Open link, …") that is
    routed through the presentation's `openURL` action, so the host authority
    is the only path (NR09C.1).

## Tests

- Core:
  - `nr09c2PlanDerivesBlockAndInlineAccessibilityFromTypedContent`
- Native (macOS):
  - `nr09c2PreparedBlocksCarryTypedAccessibility`
  - `nr09c2InlineImageAttachmentsAnnounceTheirRole`
  - `nr09c2AdmittedLinksStayReachableWhereALabelReplacesText`
- Test inventories: Core 113 → 114, native 80 → 83.

## Known limitations (disclosed)

- **Formulas** are spoken as their TeX source. There is no MathSpeak or
  MathML semantics.
- **Tables** expose a summary and header traits, not a native accessibility
  grid. Cells carry no row/column position.
- **List items** carry no "item n of m" position. Only the container announces
  its count.
- **Mermaid artwork** keeps its source label. It is outside the scope of this
  slice.
- **Not tested here:** view modifiers are not introspected; the VoiceOver
  rotor, heading navigation and focus order are covered by the owner-run
  review checklist.

## Evidence

- RED `7424285`:
  - macOS CI `core (xcode-27)` failed exactly the four `nr09c2*` tests:
    Core 114 tests with 15 issues; native 83 tests with 4 issues. The other
    80 native tests passed.
  - Portable run locally (Linux, Swift 6.4.3): only the Core test failed.
- GREEN `e20588b`:
  - macOS failed one existing witness,
    `nr09b7SemanticRichArtworkBindsExactBlockAndInlineOccurrences`. It
    asserted the old inline formula label `Alpha $a$ text.`
  - That label change is intended. The witness and the NR08D
    integrated-composition witness now assert the new exact strings:
    `Alpha Formula, a text.` and
    `A Image, badge and Formula, \frac{1}{2}, again Formula, \frac{1}{2}.`
  - Unbound and failed formulas still read as their delimited source. Those
    assertions are unchanged.
- CI on `feace22`:
  - `core (ubuntu-24.04)`: success.
  - `core (xcode-27)`: success. Core 114/114, native 83/83 (including the
    four `nr09c2*` tests), with all adapters and NR08D qualification green.
