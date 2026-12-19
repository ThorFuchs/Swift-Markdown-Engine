# NR09E — Native layout follows the donor box model

## Owner decision (2026-12-09)

Align all three layout findings of the NR09D.2 WebKit comparison
(`Docs/NR09D-CROSS-RENDERER-COMPARISON.md`, D2-F1 to D2-F3) with View
Markdown. The style contract is unchanged; this wave changes the native
layout model only. No donor, ViewMarkdown, dependency or public-release
change. WebKit stays in the separate qualification package.

## Contract

| # | Rule | Native implementation |
| --- | --- | --- |
| F1 | Adjacent sibling spacing collapses to `max(previous.after, next.before)` | Core `SemanticSequenceSpacing.placements` computes the effective outer spacing per child. Each interior gap is carried once, by the later child's `before`. The sequence row adjusts each block's own local spacing to that value. |
| F1 | Root edges belong to the host | `SemanticSequenceEdges.suppressed` for the document sequence. The first child's `before` and the last child's `after` are 0, as CSS margins collapse through the `main` box. |
| F2 | A paragraph as first or last child of a list item or endnote has no edge spacing | `.paragraphsSuppressed` for list-item and footnote sequences, matching donor `li > p:first-child` / `li > p:last-child`. Other first or last children keep their spacing. |
| F2 | Quote interiors keep their spacing | `.retained` for quote sequences. The quote's 8 px block padding contains its children's margins, as in CSS. |
| F3 | Each text line occupies a full line box (font size × line height) | `NativeSemanticLineBox`: the extra native line spacing between lines, plus half of it above the first and below the last line (CSS half-leading). Applied to paragraphs, headings, table cells and code blocks. |
| F3 | Code blocks | Donor `pre` inset of 16 instead of 12. The fence's final line terminator is not displayed as an empty line; `literal` keeps the exact source bytes. |
| F3 | List markers stay on the first line | The top-aligned marker is inset by the item paragraph's half-leading. |

**Public API additions**

- Core:
  - `SemanticSequenceEdges`
  - `SemanticSequenceSpacingEntry`
  - `SemanticSequenceSpacing`
  - a public initializer for `SemanticLocalBlockSpacing`
- Native:
  - `NativeSemanticLineBox`
  - `NativeSemanticSequenceBlock.placementSpacing` and `.ownSpacing`
  - `NativeSemanticVerticalGeometry.halfLeadingPoints`
  - `NativeSemanticTableCellPreparation.lineBox`
  - `NativeSemanticCodeBlockPreparation.lineBox`, `.insetPoints` and `.displayLiteral`
  - `NativeSemanticListPlacement.markerTopInset`

## Tests

- **Core:** `nr09eSequenceSpacingCollapsesSiblingsAndAppliesEdgeRules` checks the
  collapse, the three edge rules, and that the applied sum equals the
  collapsed gaps.
- **Native** (`Tests/SwiftUIMDTests/NativeSemanticLayoutAlignmentTests.swift`):
  seven whole-document heights against the WebKit values of the same layout
  at the canonical default (17 px, line height 1.5, tolerance 1.5 pt):

  | Case | Expected height |
  | --- | --- |
  | Single-line paragraph | 25.5 |
  | Hard-break paragraph | 51 |
  | Paragraph → h2 | 87.5 |
  | Paragraph → paragraph | 67 |
  | Tight and loose list | 55 |
  | Quote | 57.5 |
  | Table | 86 |
  | Code block | 57.5 |

- **NR09D.2:** the whole-document height bound against WebKit is tightened
  from 0.8–1.25 to 0.98–1.02.
- **Adjusted witness:** `nr09bNativeVerticalActualBaselineIntervalsAndLocalPadding`.
  Its unpadded reference now includes the line box's half-leading. The local
  spacing expansions (8 and 20 pt) are unchanged, and the test additionally
  asserts `halfLeadingPoints == extra / 2`.

## Limitations

- **Edge children in list items.** Only paragraphs lose their edge spacing,
  as in the donor. A non-paragraph child at a list-item edge, such as a code
  block, keeps its margin inside the item. In CSS that margin would collapse
  through the `li` with the item gap.
- **Mixed metrics.** For deferred mixed-font or attachment paragraphs, the
  edge half-leading follows the reference font's line box. The interior line
  spacing stays deferred, as before.
- **Marker inset.** The inset uses the list-item paragraph line box. A first
  child that is not a paragraph keeps the same inset.
- **Not a pixel-identity claim.** Font metrics, the font actually used and
  native rounding still differ.

## CI evidence

**RED** `209cde7`, run `48313211792`:

- macOS job `148335589504` failed in exactly the 7 new `nr09e…` tests.
  The other 92 native tests and all 120 Core tests passed.
- Ubuntu job `148335589906` passed all 120 Core tests, but its log
  verifier reported `Process count mismatch`: 44 test-passed lines were
  missing from the captured log. The commit changes no Linux-compiled
  code, and the GREEN Ubuntu run below verified completely, so this is
  recorded as a lost-output incident, not a test failure.

**GREEN** `53fa86c`, run `48313464203`:

- Ubuntu job `148336484275`: 121 Core tests passed; the log verified
  exactly.
- macOS job `148336483748`: 99 native and 121 Core tests passed; all
  adapter, witness, integrated and comparison steps passed.

**NR09D.2 heights after NR09E** at a width of 720 pt, light and dark:

| Renderer | Height |
| --- | --- |
| WebKit | 717.98 pt |
| Native | 719 pt |

The ratio is 1.001; before NR09E it was 1.137.

Per block, each measured alone (root edges belong to the host):

| # | WebKit box height | Native |
| --- | --- | --- |
| 1 | h1 40.80 | 41 |
| 2 | p 25.5 | 26 |
| 3 | h2 30 | 30 |
| 4 | h3 25.19 | 26 |
| 5 | blockquote 57.5 | 58 |
| 6–8 | ul, ol, task ul 55 | 55 |
| 9 | table 86 | 87 |
| 10 | pre 57.5 | 58 |
| 11 | hr 1 | 1 |
| 12 | p 25.5 | 26 |

The remaining differences are below 1 pt per block: native layout rounds
to whole points.
