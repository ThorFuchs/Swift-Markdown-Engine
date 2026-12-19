# NR09B.7b.3 — semantic image binding

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9` (PR #40),
stacked on NR09B.7b.2. Third binding slice of NR09B.7b. It keeps the NR08C
rules: explicit host-admitted still PNG/JPEG bytes, an immutable catalog for
one exact source, and no URL or path inference, I/O or automatic loading.

## Portable (Core)

- `SemanticCompoundCompositionPlan.imageOccurrences` lists the actual image
  runs in document order: paragraphs, headings and table cells. The
  traversal is the same one `richOccurrences` uses, now shared as
  `forEachLeafInDocumentOrder`.
- Each occurrence carries:
  - its run ID;
  - the containing block ID;
  - the opaque parsed reference;
  - standalone eligibility. Only the sole unlinked run of a paragraph is
    eligible, and quote, list and endnote paragraphs count.

## Native

`NativeSemanticImages.prepare(resources:display:plan:)` binds a catalog only
when its source bytes equal the prepared source and the plan has the same
revision. It considers the first 32 occurrences, the budget of the legacy
presentation:

- **Standalone-eligible occurrence:** becomes a responsive
  `NativeRasterImageView` in place of the paragraph text, at the paragraph's
  admitted local spacing. The label stays accessible.
- **Every other image:** becomes a measured inline reservation
  (`inlineAttachments`) for the next semantic preparation. It merges with
  formula attachments, whose occurrence IDs are disjoint.
- **Missing keys:** keep the literal image label.

`NativeSemanticSequenceView` and `NativeSemanticFocusedSequenceView` take an
optional `images`. A value of another revision is refused at the view
boundary.

## Tests

Inventories change: portable goes from 111 to 112 and native from 99 to 101.
The new tests are:

- `nr09b7PlanCollectsImageOccurrencesWithStandaloneEligibility` (portable)
- `nr09b7SemanticImagesBindStandaloneAndInlineOccurrences`
- `nr09b7SemanticImagesPaintOnlyWhenBound` (PNG `nr09b7b3-images`)

RED scaffold: the collector returns no occurrence and the binding admits
nothing. Expected RED:

- Portable: 112 start, 111 pass, the collector witness fails. This was
  observed locally on Linux with Swift 6.4.3.
- Native: 101 start, 99 pass, both new native witnesses fail.

No dependency, pin or platform floor changes.

GREEN collects and binds within the budget. Locally on Linux with Swift
6.4.3, portable passes 112/112.

## Observed CI evidence

- RED `c1a68d9` and GREEN `780a612` both failed to compile on macOS. The
  catalog fixture nested `#require` inside `#require`, which is a recursive
  macro expansion error. Because of this, the RED test failure was not
  observed in CI.
- `f44cc4e` hoists the inner value into a local. The test and production
  semantics are unchanged. macOS and Linux are both green.
