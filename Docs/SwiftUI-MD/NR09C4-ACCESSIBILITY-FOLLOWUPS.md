# NR09C.4: accessibility follow-ups

This small wave follows the accepted NR09C VoiceOver/keyboard review (PR #42).
It covers the follow-up points left open there:

- table cell positions;
- list item positions;
- localized status texts;
- a measurement of the link tint.

It adds no new dependency, makes no merge and creates no release.

## Contract

### Table cells

Core derives each cell's position from the typed table:
`TableDisplayProjection.cellAccessibility` gives a
`SemanticTableCellAccessibility` value per actual cell id. That value holds:

- `row` and `column`, both 1-based; `row` counts header rows;
- `isHeader`;
- `columnHeader`: the plain text of the column's first header cell, for body
  cells only.

Two rules apply to `columnHeader`. An empty header cell gives no spoken name.
The name is bounded to `TableDisplayProjection.maximumSpokenHeaderLength`
(120 characters).

The native table preparation carries the value per cell
(`NativeSemanticTableCellPreparation.accessibility`); nothing is inferred in a
view. Each cell is one accessibility element (`children: .combine`). The
cell's own text remains its label, and its position is its value:

| Cell | English | German |
| --- | --- | --- |
| Body cell with a column header | "Price, row 3, column 2" | "Price, Zeile 3, Spalte 2" |
| Body cell without a column header | "Row 2, column 1" | "Zeile 2, Spalte 1" |
| Header cell | "Column header, column 2" | "Spaltenüberschrift, Spalte 2" |

Header cells keep the `.isHeader` trait.

### List items

`NativeSemanticMarkerRenderer.prepare(item, position:of:)` records the item's
position and the list's item count. Two cases are refused:

- a position outside `1...count`;
- only one of the two values given.

`NativeSemanticCompoundPlacementRenderer.prepareList` always passes both.

`NativeSemanticMarkerPreparation.spokenLabel(_:)` composes one label from
three parts:

- the position, "Item 2 of 5" or "Eintrag 2 von 5";
- the author's counter, only when it differs from the position: "Item 3, 1 of
  2" for a list that starts at 3, and likewise "Item c, 3 of 5" for an
  alphabetic counter;
- the task state: "Item 1 of 2, Checked task".

With a position, the marker is one accessibility element with that label.
Without a position, which only direct callers produce, the marker's parts
speak as before.

### Status texts

The following texts now come from `SemanticAccessibilityStrings` in English
and German:

- loading: "Markdown wird vorbereitet…";
- preparation failure: "Markdown konnte nicht vorbereitet werden";
- source preview truncation;
- the deferred block note ("Original-Markdown erhalten");
- the defensive missing-sequence text.

The source view derives the strings from `@Environment(\.locale)`, the same
way it derives the preparation language. A source scan test guarantees that
no `Text("…")`, `Label("…")`, `ProgressView("…")`, `Button("…")` or
`accessibility{Label,Hint,Value}("…")` literal remains in
`Sources/SwiftUIMD`. Such a literal would be looked up as a host-bundle key
and stay untranslated. The adapters contain no such literal outside their
specimens.

### Link tint (measurement)

The question was whether SwiftUI tints admitted link runs with the accent
colour instead of the theme's semantic link foreground.

The test renders the same single-link paragraph twice with `ImageRenderer`:
once inert (no authority) and once admitted (with a token). It compares the
average ink colour of the two renders. The difference must stay below 24 per
channel.

**Result on macOS 27 / Xcode 27.2:** the test passed already in the RED run.
The admitted link keeps the semantic foreground, and no fix is needed. The
test stays as a regression guard.

## Tests

- **Core (portable, 4 tests):**
  - `nr09c4TableCellsCarryTypedPositionAndColumnHeader`
  - `nr09c4SpokenHeaderNamesAreBounded`
  - `nr09c4CellListItemAndStatusStringsAreLocalized`
  - `nr09c4NativeRendererHasNoLocalizedStringKeyLiterals`
- **Native (macOS, 3 tests):**
  - `nr09c4TableCellsCarryPreparedPositionAndHeader`
  - `nr09c4ListMarkersAnnounceTheirPosition`
  - `nr09c4AdmittedLinksKeepTheSemanticForeground`
- **Inventories** in `Scripts/verify-nr09b-context.py`: Core 116 → 120,
  native 89 → 92.

## CI evidence

**RED `48b5912`** (the new API returned stub values): run `48303611727`.

- Ubuntu job `148302116570`: the 4 Core tests failed.
- macOS job `148302117255` (`core (xcode-27)`):
  - the 4 Core tests failed;
  - the native table-cell and list-marker tests failed;
  - the link tint measurement passed. It is a measurement, not a RED test.

**GREEN `009d795`:** run `48303693774`.

- Ubuntu job `148302400544`: 120 Core tests passed.
- macOS job `148302401061`: 92 native and 120 Core tests passed, along
  with the adapter suites.

The later commits only add documentation and the specimen review fixture
(an ordered list with the `)` delimiter starting at 3).

## Known limitations (disclosed)

- **Tint measured offscreen only.** The tint was measured with
  `ImageRenderer` in light mode. Interactive hover or pressed states and
  dark mode were not measured.
- **No native table navigation.** SwiftUI offers no table rotor
  (`accessibilityTable`-style row and column navigation) for this
  composition. The position is spoken as a value; navigation remains
  element by element.
- **Built-in languages only.** The strings are still the built-in English
  and German tables. A host-extensible String Catalog is not part of this
  wave.
- **Manual review open.** These changes have no VoiceOver review yet. The
  owner checklist `NR09C-VOICEOVER-KEYBOARD-REVIEW.md` has an appended
  section for them.
