# NR09B.6b.1 — table geometry (parallel RED)

Stack only on the B.6a GREEN candidate, not its qualification result.
Do not move PR #15 until its exact independent GREEN gate closes.

Three new portable methods specify actual prepared table geometry:
- Preserve original column order, physical GFM left/center/right/none,
  header and one-based body ordinal, empty cells, exact cell/run IDs,
  rich and link metadata. No reparse, invented cells, synthetic IDs.
- V2 width is fill-available or fixed logical maximum (rem at 16px,
  not text zoom), local block spacing from B.5a, explicit table surface.
  V1 preserves legacy intrinsic fit/scroll and no V2 table geometry
  request; admitted V1 header cell properties remain active.
- Local table/row/cell surfaces stay separate. All body rows retain
  declared row paint; only odd body rows paint it, even rows are
  transparent. Row foreground applies to even and odd rows. Cell
  explicit foreground wins. Header weight/foreground via B.3/B.4.
  No implicit gradient duplication per cell or copying paint into text.
- Canonical rule 1 logical px in mode rule color; cell padding 8px
  block / 9.6px inline, independent of zoom. V1 these are donor
  declaration requests, not a claim the existing native Grid uses them.
- Refuse foreign context and wrong block type; use exact actual
  indexed row, cell and run paths. No physical grid geometry yet.
  Future native renderer must measure common column widths and row
  heights, paint each row surface once at full row geometry, layer
  cell backgrounds above it, and keep physical source alignment.
  Overflow policy and attachment rebind remain separate.

Nil scaffold only. Expected three new named RED failures when B.6a
passes. GREEN will add actual donor declaration witnesses. No native
table renderer, CSS computed parity, merge, dependency or donor change.
