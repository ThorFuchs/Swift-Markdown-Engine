# NR09D: cross-renderer semantic comparison

NR09D compares the native semantic renderer with the ViewMarkdown donor
renderer (pinned CSS projector `814c00c5`). The comparison is per role and
property, against the approved contract. Every difference is classified
explicitly. NR09D does not promise pixel-identical output.

## Owner decisions (2026-12-09)

- **NR09B-C01: the native contract is kept.**
  - A task item is a list item plus its explicit task values.
  - The donor stylesheet sets an absent task value to
    `font-family: inherit` (and likewise for size, weight and style). That
    skips the list-item declaration on the same element, so a task item
    falls back to the list's font. This is recorded as a donor defect.
  - Proposed donor fix (not done here): emit no declaration for an absent
    task value, so the `main li` rule still applies.
- **Depth.** The comparison runs in two steps:
  - D.1: a portable, declaration-level comparison.
  - D.2: a computed comparison in WebKit on macOS, with side-by-side
    evidence.

  WebKit is used only in a separate qualification package. It stays out of
  the root package and out of the visible renderer.

## Slices

| Slice | Content | Platform |
| --- | --- | --- |
| D.1 | Author-cascade model of the donor's actual stylesheet against the native Core projections; generated matrix `NR09D-DECLARATION-MATRIX.md` | Linux + macOS |
| D.2 | Donor HTML + CSS in an offscreen WKWebView: `getComputedStyle` and element boxes against the native prepared geometry, with tolerances, plus side-by-side screenshots | macOS (qualification only) |
| D.3 | Owner review of the side-by-side evidence and the final difference list | manual |

## D.1: declaration-level comparison

`Qualification/NR09A/Tests/SemanticStyleWitnessTests/NR09DDeclarationComparisonTests.swift`

- **Fixtures** (both in light and dark mode):
  - The embedded canonical default, converted field by field to the donor
    model.
  - An authored "varied" theme with explicit and absent values per role,
    including the C01 configuration: a list-item font and a task item
    without a font.
- **Donor side.**
  - The real `ReaderThemeCSSProjector.project` stylesheet is parsed into
    rules.
  - A small author-cascade model evaluates it along the element chain
    `:root > body > main > …`. The model covers:
    - specificity tiers per selector, with ties broken by stylesheet order;
    - `inherit` and `bolder`;
    - `rem` resolved to 16 px;
    - inherited properties (font-family, font-size, font-weight,
      font-style, color, line-height) versus non-inherited ones (margins,
      background).
  - User-agent defaults are outside the model; D.2 measures them.
- **Native side.** The Core projections:
  - `SemanticTypographyProjection`;
  - `SemanticPaintProjection` (foreground, surface);
  - `SemanticGeometryProjection` (leading, block spacing).
- **Paths compared.**
  - Paragraph, h1–h6, quote, paragraph in a quote and code.
  - Inline strong, emphasis, link, strikethrough and inline code.
  - Both list kinds, plus list item and task item, each with and without a
    paragraph.
  - Table, header cell and body cell.
- **Result: 756 comparisons, 752 equal, 4 classified differences.** All 4 are
  NR09B-C01: the task-item font and the font of the paragraph inside a task
  item, in the varied fixture, in light and dark mode.
- **Strict.** An unclassified or vanished difference fails the test.
- **Matrix.** With `NR09D_MATRIX_OUT`, the test writes the full matrix. CI
  regenerates it and compares it with `Docs/NR09D-DECLARATION-MATRIX.md`.

### D.1 limitations

- **Author cascade only.** The model is a deliberate subset of CSS and has no
  user-agent stylesheet. Computed values therefore remain D.2's question:
  for example `strong` with an inherited weight, heading margins without an
  author value, or `em` without a slant.
- **Properties not compared** in D.1:
  - text alignment and first-line indent;
  - measure and list indent;
  - markers and checkboxes;
  - table rules and padding;
  - text decoration.
- **Not values.** Font availability and fallback, and the native point
  conversion, are not compared values.

## D.2: computed WebKit comparison

`Qualification/NR09D` is a separate, macOS-only qualification package. It
depends on the root package, the NR09A donor model and SwiftGFM. WebKit is
imported only there.

- **Document.** One fixture: headings 1–3, a paragraph with strong,
  emphasis, a link, strikethrough and inline code, a quote, two lists, a
  task list, a table, a code block, a thematic break and a closing
  paragraph.
- **Donor side.**
  - SwiftGFM's cmark-gfm HTML is wrapped in `<main>` and styled with the
    pinned donor stylesheet of the canonical default, in light and dark
    mode.
  - An offscreen `WKWebView`, 720 pt wide with page JavaScript disabled,
    lays it out.
  - The test reads `getComputedStyle` for 19 probes; user-agent defaults are
    included.
- **Native side.** The same normalized vocabulary, taken from the semantic
  projections the native renderer uses.
- **Compared properties:**
  - font family (declared list), size, weight and style;
  - colour;
  - line height (as a ratio);
  - for block roles: margin-top, margin-bottom and background.
- **Result: 288 comparisons, 286 equal, 2 classified.**
  - The 2 classified values are the heading-2 bottom margin: WebKit computes
    9.594 px for the requested 9.6 px, because it stores lengths in 1/64 px
    layout units. The request is the same.
  - All user-agent-sensitive cases agree. Examples: `strong` weight,
    heading margins, `em` slant, and the bottom margins of the code block
    and the table.
- **Strict.** An unclassified or vanished difference fails the test.
- **Evidence** in the macOS CI artifact (`swiftuimd-evidence/nr09d/`):
  - `nr09d-side-by-side-{light,dark}.png`: WebKit left, native right;
  - `nr09d-computed-matrix.md`;
  - the test log.

### D.2 layout findings (documented, not fixed in NR09D)

**Document height** at a width of 720 pt, in light and dark mode:

| Renderer | Height |
| --- | --- |
| WebKit | 717.98 pt |
| Native | 816 pt |

The ratio is 1.137, inside the disclosed bound of 0.8–1.25.

The per-block measurement explains the gap exactly. The native total equals
the sum of the native blocks measured alone, each with its own spacing:
64 + 36 + 71 + 61 + 68 + 3 × 92 + 91 + 80 + 33 + 36 = 816.

| # | Finding | WebKit (donor CSS) | Native | Effect |
| --- | --- | --- | --- | --- |
| D2-F1 | Sibling vertical margins | Collapsed: max(after, before) | Added: after + before (deliberate, `BlockSpacing` contract) | Native is taller, e.g. paragraph → h2: 32 vs 48 |
| D2-F2 | Paragraphs in list items | Tight list items have no `<p>`; in loose items the first and last child margins are 0 | An item's paragraph keeps its paragraph spacing (16 px after) | +16 per tight item; a 2-item list is 92 vs 71 |
| D2-F3 | Line box of a text block | `line-height` 1.5 gives each line, including the first and last, a 25.5 px box | Leading only between lines; a single line is about 20 px | Native is about 5.5 px shorter per single-line block |

The computed style values agree. These three findings are differences of
the layout model, not of the style. Fixing them changes runtime layout,
which needs a separate owner decision. A proposal is recorded under "Open
decisions" below.

### D.2 limitations

- **One fixture, canonical default only.** Images, math, footnotes and raw
  HTML are not in the fixture. The varied theme is covered by D.1.
- **Declared families only.** Font-family compares the declared lists, not
  the actually used font. Font availability and fallback differ by
  renderer.
- **Height is evidence, not parity.** The bound is disclosed, and only the
  per-block measurement explains the gap.
- **Screenshots** are evidence for the owner review (D.3), not a pixel
  comparison.

## Open decisions (for the owner)

- **D2-F1, F2 and F3** are runtime layout changes, not part of NR09D. A
  follow-up slice could:
  - zero the spacing of a paragraph as the first or last child of a list
    item (F2), matching the donor;
  - adopt collapsed sibling spacing (max) for adjacent blocks (F1);
  - distribute half-leading on the first and last line (F3).

  Each changes existing native geometry witnesses.

  **Decided 2026-12-09:** align all three in NR09E
  (`Docs/NR09E-LAYOUT-ALIGNMENT.md`).

## CI evidence

**D.1**

- RED `242c1c0` (C01 unclassified): run `48307679240`. Ubuntu job
  `148316255900` and macOS job `148316255268` each failed only in
  `nr09dDeclarationComparisonMatchesClassifiedDifferences`, with exactly
  the 4 C01 rows.
- GREEN `6f3df20`: Ubuntu job `148316537701` and macOS job `148316537164`
  passed. 18 witness tests ran, and the CI matrix diff against
  `Docs/NR09D-DECLARATION-MATRIX.md` was clean.

**D.2**

- RED `ef3d174` (differences unclassified): macOS job `148318468576`.
  - 288 comparisons, 286 equal.
  - The 2 unclassified rows were the heading-2 margin-bottom
    (9.594 / 9.6).
- GREEN `963dcdb`: Ubuntu job `148321484944` and macOS job `148321484139`
  passed. The per-block heights above come from that log.
