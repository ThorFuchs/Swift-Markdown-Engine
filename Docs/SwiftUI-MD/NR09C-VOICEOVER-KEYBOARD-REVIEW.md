# NR09C — Owner VoiceOver and keyboard review checklist

Owner decision 2026-12-09 (AGENTS.md, NR09C): this manual review is the
acceptance gate of the wave.

The automated tests prove the prepared semantics, tokens, routing and strings
(see `Docs/NR09C1-*`, `NR09C2-*`, `NR09C3-*`, `NR09C3B-*`). They do not prove
what VoiceOver says or how the keyboard moves.

## Setup

1. Build and run the specimen on macOS 27 with Xcode 27:
   `swift run SwiftUIMDSpecimen` from the repository root.
2. Turn on **Review**. The status line under the toolbar shows every
   activation the host receives. The host admits only `https` links, records
   activations instead of opening them, and scrolls endnote jumps through its
   own `ScrollViewReader`.
3. Turn on VoiceOver (⌘F5). Also enable *Keyboard navigation* in System
   Settings → Keyboard so Tab reaches controls.
4. Repeat every section with **Language** set to *English* and to *Deutsch*.

Record each item as pass, fail (with what was heard or seen) or not
applicable.

## A. Links (NR09C.1)

- [ ] VoiceOver announces "secure guide" as a **link**. "mail link" and
      "broken link" are announced as plain text, not as links.
- [ ] Activating "secure guide" (VO-Space, or a click) shows
      `Activated https://example.org/guide` in the status line. No browser
      opens.
- [ ] The mail and invalid links cannot be activated; the status line does not
      change.
- [ ] The VoiceOver rotor's *Links* list contains exactly one link (plus
      footnote references, see E).
- [ ] Note the colour of the admitted link (theme foreground or accent tint).
      This is a known open question.

## B. Headings (NR09C.2)

- [ ] The rotor's *Headings* list shows "Accessibility review" (level 1),
      "Semantics" and "Endnotes" (level 2).
- [ ] VO-⌘H moves between them, and the level is announced.

## C. Lists, tasks and tables (NR09C.2)

- [ ] The task list is announced as "List, 3 items, 1 of 2 tasks done"
      (German: "Liste, 3 Einträge, 1 von 2 Aufgaben erledigt").
- [ ] Task markers read "Checked task"/"Unchecked task" (German: "Erledigte
      Aufgabe"/"Offene Aufgabe").
- [ ] The numbered list reads "Numbered list, 2 items", and the counters
      "1." and "2." are read.
- [ ] The table reads "Table, 3 rows, 2 columns" (German: "Tabelle, 3 Zeilen,
      2 Spalten"). Header cells are announced as headers, and every cell is
      reachable.
- [ ] Known limitation: cells carry no row/column position.

## D. Formulas and images (NR09C.2)

- [ ] The display formula is one element: "Formula, E = mc^2" (German:
      "Formel, …").
- [ ] The inline formula without a rich provider reads its delimited source
      `$a^2 + b^2$`. With a provider (for example SwiftUIMDRich or
      SwiftUIMDMath) it reads "Formula, a^2 + b^2".
- [ ] The uncatalogued image reads its visible fallback text. With a host
      catalog, a standalone image is one image element labelled with its alt
      text, and an inline image reads "Image, diagram".
- [ ] The thematic break reads "Thematic break" (German: "Trennlinie").

## E. Endnote navigation (NR09C.3a)

- [ ] The superscript numbers 1 and 2 are activatable (links).
- [ ] Activating number 1 shows `Jump to footnote 1`, and the view scrolls so
      the note is at the top.
- [ ] Each note has one ↩︎ backlink per reference. Here each note has two,
      numbered ↩︎1 and ↩︎2.
- [ ] Backlinks read "Back to reference 2 of footnote 1" (German: "Zurück zu
      Verweis 2 von Fußnote 1").
- [ ] Activating a backlink scrolls to the block that contains that reference
      (the paragraph, or the quote).
- [ ] The note number in the gutter reads "Footnote 1" (German: "Fußnote 1").
- [ ] Known limitation: after a jump, VoiceOver focus stays where it was. A
      host can move it; the renderer does not.

## F. Keyboard

- [ ] Tab and Shift-Tab reach the admitted link, the footnote references and
      the backlink buttons in document order, and nothing that was refused.
- [ ] Space/Return on a focused backlink performs the jump.
- [ ] No keyboard trap: focus can leave the document.

## G. Reader navigation chrome (NR09C.3b)

The reader navigation chrome is not in the specimen; a host shows it with
`NativeSemanticReaderNavigationView`.

- [ ] In German the chrome reads "Dokument", "Zitat", "Eintrag …", "Zurück",
      "Fokussieren auf", and the hints are in German.

## H. Follow-ups (NR09C.4)

Use the Review mode of the specimen.

- [ ] A table body cell reads its text, then "Price, row 2, column 2" (German
      "Zeile/Spalte"); header cells read "Column header, column n".
- [ ] A list marker reads "Item 2 of 3"; a task marker adds "Checked task" or
      "Unchecked task"; an ordered list starting at 3 reads "Item 3, 1 of n".
- [ ] With the language set to German, the loading text reads "Markdown wird
      vorbereitet…".
- [ ] An admitted link uses the theme's link colour, not the system accent,
      in light and dark mode and while it is pressed.

## Result

Owner verdict: ______ (accept / accept with follow-ups / reject)

Follow-ups noted: ______
