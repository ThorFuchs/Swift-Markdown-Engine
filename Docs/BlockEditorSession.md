# Blockeditor auf MarkdownSession

Designnotiz · 19.12.2026 · Status: angenommen. PR 1 und SwiftUI-MD PR 60 sind auf `main` (`5726f3a`, `25417d9`).

Diese Notiz beschreibt, wie der Blockeditor aus SwiftUI-MD auf die interaktive Session dieser Engine abgebildet wird. Sie ändert keine Entscheidung aus [ADR 0001](Architecture.md), sondern legt die Schnittstelle zwischen Editor und Session fest und benennt die Lücken, die vor der Umstellung geschlossen werden müssen.

## Grundlagen

| Quelle | Stand | Inhalt |
|---|---|---|
| SwiftUI-MD [PR 60](https://github.com/ThorFuchs/SwiftUI-MD/pull/60) | `265e414` | `SwiftUIMDEditorCore`: Modi, Navigation, Strukturbefehle, Slash-Palette, semantischer Zoom, Mitlesen |
| Engine [PR 1](https://github.com/ThorFuchs/Swift-Markdown-Engine/pull/1) | `c0356a7` | [`MarkdownSession`](../Sources/MarkdownSession/MarkdownSession.swift), [`BlockIdentity.reconcile`](../Sources/MarkdownSemantics/DocumentSnapshot.swift), [AS-BUILT](AS-BUILT.md) |
| Atlas [ADR-001](https://github.com/ThorFuchs/Swift-Platform-Atlas/blob/a6cbf4d5a2601de0a4a0b0ae7096675a2650a4db/docs/engines/ADR-001.md#vom-editor-zur%C3%BCck-zur-quelle) | `a6cbf4d` | „Vom Editor zurück zur Quelle“: Host hält Datei, Cursor, Fokus und Undo. Ein Edit benennt Basisrevision und Bytebereich. Die Engine liefert betroffene Blöcke, Quellen und Diagnosen. |

## Verantwortung

```mermaid
flowchart LR
    subgraph Host["MarkDocs (Host)"]
        F["Datei, Rechte, Persistenz"]
        U["Undo-Stapel"]
    end
    subgraph Editor["SwiftUIMDEditorCore"]
        N["BlockNavigator: Modus, Fokus, Anker"]
        D["Entwurf des aktiven Blocks"]
        P["Palette, Slots, Zoom"]
        Q["Befehlswarteschlange"]
    end
    subgraph Engine["MarkdownSession"]
        R["Revision + Originalbytes"]
        I["Block-IDs, BlockDelta"]
        L["LazyBlockPlan, RenderTicket"]
    end
    F -->|open| R
    Q -->|"SourceEdit(base, range, replacement)"| R
    R --> I
    I -->|BlockDelta| N
    I -->|BlockDelta| U
    L -->|"Aktion je Block"| Editor
    N -->|"activate(BlockID?)"| L
```

- **Session**: Originalbytes, Revision, Block-IDs, Deltas, Quellen je Block, Diagnosen, Render-Gültigkeit. Sie kennt weder Fokus noch Entwurf noch Undo.
- **Editor-Core**: Modi, Fokus, Auswahl, Entwurf, Slots, Palette, Zoom und die Übersetzung eines Befehls in genau einen `SourceEdit`. Er parst nicht.
- **Host**: Datei, Berechtigungen, Speichern, Undo. Undo ist ein inverser `SourceEdit` gegen die aktuelle Revision.

## Abbildung der Operationen

### Identitäten und Koordinaten

| Editor heute | Session | Abbildung |
|---|---|---|
| `MarkdownBlockID` aus `MarkdownDocumentModel` | `BlockID` aus `DocumentSnapshot` | Die Session-ID wird die einzige Identität eines echten Blocks. `MarkdownDocumentModel` gleicht nicht mehr selbst ab, sondern übernimmt `BlockDelta`. |
| `MarkdownBlockID.provisional` (Slot) | keine | Slots bleiben reine UI. Sie erreichen die Session erst als Einfügung. |
| `PreparedMarkdownDocument.revision` (UUID) | `DocumentRevision` (laufende Nummer) | Der Editor merkt sich die Revision, gegen die er einen Edit gebaut hat. |
| `MarkdownSourceEdit(utf8Range:)` im `String` | `SourceEdit(base:range:)` in Originalbytes | Bereiche kommen aus `BlockDescriptor.span`, nicht aus `PreparedBlock.utf8Range`. Damit bleiben BOM und CRLF exakt. |

### Befehle

Jeder Befehl wird zu höchstens einem `SourceEdit` gegen die Revision, die der Editor zuletzt übernommen hat. Die Spalte „Delta“ beschreibt, was der Editor nach `apply` erwartet.

| Befehl (PR 60) | Session-Aufruf | Delta, Folge im Editor |
|---|---|---|
| Block betreten (`edit`, `activate(id, caret)`) | `activate(id)`, Entwurf aus `source(of: id)` | kein Delta. `blockPlan` liefert für den Block `.source(text)`, die übrigen bleiben lazy. |
| Tippen im Block | nichts | Entwurf bleibt im Editor. Kein Parse beim Tippen. |
| Block verlassen, `commit` | `apply(SourceEdit(base, span(id), draft))`, danach `activate(nil)` | `changed = [id]` oder bei geänderter Blockstruktur `removed`/`inserted`. Bleibt `id` nicht erhalten, gilt der Fall `editedBlockReplaced`. |
| `cancel` | `activate(nil)` | kein Delta. |
| Einfügen davor/danach, Slot, Palette | `apply` mit leerem Bereich an der Blockgrenze und `"\n\n" + Vorlage` | `inserted` enthält die neuen IDs. Der Editor fokussiert sie wie heute. Eine leere Vorlage erzeugt keinen Edit. |
| Löschen | ein Edit über die Blöcke und einen Leerzeilen-Trenner | `removed`. |
| Verschieben (Block, Auswahl) | ein Edit, der zwei benachbarte Läufe tauscht | **siehe Lücke 1** |
| Abschnitt verschieben (Zoom, Outline) | wie oben, Läufe aus `SectionOutline` | **siehe Lücke 1 und 3** |
| Duplizieren | Einfügung der Kopie nach dem Lauf | `inserted` für die Kopie. Die Originale behalten ihre IDs. **siehe Lücke 1** |
| Kopieren, Ausschneiden, Einfügen | Quelle über `source(of:)`. Ausschneiden = Löschen, Einfügen = Einfügung | wie Löschen bzw. Einfügen. |
| Zoom hinein/heraus, Outline | nichts | rein Ansicht. Braucht Überschriftenebenen, **siehe Lücke 3**. |
| Mitlesen (`highlightedSourceRange`) | Bytebereich gegen `BlockDescriptor.span` | kein Delta, kein Fokus, keine Quelländerung. |
| Externe Änderung, Undo, Redo | Host baut `SourceEdit` gegen die aktuelle Revision | Delta wie bei jedem Edit. Der Editor verlässt einen aktiven Block, dessen ID verschwindet, und behält den Entwurf. |

### Basisrevision und Warteschlange

PR 60 reiht Operationen in einer Kette ein und baut jeden Edit erst gegen das Dokument, das beim Start der Operation gilt. Das bleibt so. Die Session prüft `edit.base == snapshot.revision` und lehnt sonst mit `SessionError.staleBase` ab. Der Editor behandelt das wie heute „The document changed while the edit was applied“: ein Entwurf geht nie verloren (`commitFailed` mit Entwurf).

Der Entwurf eines aktiven Blocks gehört dem Editor. Ein späteres Delta, das den aktiven Block nur verschiebt, ändert den Entwurf nicht. Entfernt ein Delta den aktiven Block, setzt die Session `activeBlock` auf nil und der Editor meldet `editedBlockReplaced(draft:)`.

### Rendering inaktiver Blöcke

PR 60 zeigt inaktive Blöcke als Quelle. Für den gerenderten Modus liefert `blockPlan(visible:prefetch:)` Aktionen je Block. Der Editor ruft ihn mit dem sichtbaren Indexbereich seiner `ScrollView` auf. `BlockDelta.cancelledRequests` und `deliver` verhindern, dass ein spätes Ergebnis einer alten Revision einen Block überschreibt.

## Lücken

1. **Stabile Block-IDs beim Verschieben.** Ein Verschieben ist ein einziger Ersatz über beide Läufe. Die Session sieht nur Bytes, keine Absicht.
   - Die Engine gleicht heute Präfix und Suffix ab und vergibt in der geänderten Mitte die alte ID an derselben Position, wenn die Blockart passt. Beim Tausch der Abschnitte `[Ha, Pa, Hb, Pb] → [Hb, Pb, Ha, Pa]` bleiben die IDs also an ihrer Position und wechseln den Inhalt. Alle vier Blöcke gelten als `changed`.
   - `MarkdownDocumentModel.match` in SwiftUI-MD gleicht in der Mitte ordnungserhaltend nach `contentKey` ab. Derselbe Tausch behält `Hb` und `Pb`, gibt `Ha` und `Pa` neue IDs und meldet die alten als entfernt.
   - Beide Ergebnisse sind falsch für den Editor: Fokus, Auswahl, Render-Tickets und künftige Anmerkungen hängen an der ID und müssen mit dem Inhalt wandern. Die beiden Abgleiche widersprechen sich außerdem; nach der Umstellung darf es nur einen geben.
   - **Vorschlag:** (a) Die Session erhält strukturelle Edits mit Absicht, etwa `apply(_ edit: SourceEdit, moving: [BlockID])` oder einen eigenen Typ `StructuralEdit` (`move`, `duplicate`, `delete`, `insert`). Die Session baut den Byte-Ersatz selbst aus ihren Spans und vergibt die IDs aus der Absicht. Die Byte-Logik aus `BlockSourceEdits` zieht dafür in die Engine. (b) Für Textedits, Undo und externe Änderungen gleicht `BlockIdentity.reconcile` in der Mitte zuerst nach `contentDigest` ohne Ordnungszwang ab (eindeutige Digests zuerst), dann positionsweise nach Art. Bei mehrdeutigen Digests, etwa nach Duplizieren, gilt die Position.
   - **Stand:** (b) ist umgesetzt. `BlockIdentity.reconcile` gleicht die geänderte Mitte zuerst nach Inhalt ab, danach nach Position und Art. Die Tests in `BlockIdentityTests` decken Abschnittstausch, Undo eines Verschiebens, Duplizieren mit anschließendem Verschieben, Verschieben mit gleichzeitiger Änderung und ein laufendes Render-Ticket ab. (a) bleibt offen, bis der Editor-Adapter (Schritt 5) strukturelle Befehle an die Session gibt.
   - Akzeptanz: Abschnittstausch, Verschieben einer Mehrfachauswahl, Duplizieren mit anschließendem Verschieben und Undo eines Verschiebens behalten jede ID am Inhalt. `changed` ist leer, nur Reihenfolge ändert sich. Ein frischer Parse liefert dieselbe Semantik.
2. **Reihenfolge im Delta.** `BlockDelta` kennt `inserted`, `removed`, `changed` und `unchanged`, aber keine Bewegung. Der Editor muss die neue Reihenfolge sonst aus `snapshot.blocks` rekonstruieren. Umgesetzt: `BlockDelta.moved` nennt die kleinste Menge von Blöcken, deren relative Lage sich geändert hat (Komplement einer längsten aufsteigenden Teilfolge, `BlockOrder.moved`). Die neue Ordnung ist die Blockfolge des Snapshots.
3. **Überschriftenebene im Deskriptor.** `SectionOutline` braucht die Ebene jeder Überschrift. `BlockDescriptor` hat nur `kind == .heading`. Umgesetzt: `BlockDescriptor.headingLevel` (ATX und Setext). Eine gemeinsame `SectionOutline` in `MarkdownSemantics` folgt mit dem Adapter.
4. **Vollständiger Parse je Revision.** Die Session parst bei jedem Edit die ganze Quelle (AS-BUILT, Grenze 4). PR 60 misst im 2-MB-Buch mit 4.650 Blöcken 22 bis 36 ms für das fensterweise Neuvorbereiten. Für die Session ist dieser Wert noch nicht gemessen. Vorschlag: denselben Skalentest gegen `apply` fahren, danach die Fenstervorbereitung aus `MarkdownSourceEdit.swift` als Parse-Schritt der Session übernehmen, mit Vergleich zum frischen Parse.
5. **Vorbereitung je Block.** Geschlossen mit `25417d9`: `MarkdownSession.nativePreparation()` bereitet aus dem Session-Parse vor und übernimmt jeden Block, dessen `BlockID` und `BlockContentKey` gleich bleiben. Die Übernahme hängt an der ID. Solange Lücke 1 offen ist, wird ein verschobener Block deshalb neu vorbereitet statt übernommen.
6. **Knotenbudget.** PR 60 meldet, dass ein dichtes 2-MB-Dokument `maximumNodes` (100.000) überschreitet. Die Session braucht ein eigenes, gemeldetes Budget statt eines stillen Abbruchs.
7. **Koordinaten des Entwurfs.** Der Editor rechnet in UTF-8-Offsets eines `String`. Wenn der Host die Datei mit BOM oder CRLF anders dekodiert, weichen sie von Originalbytes ab. Der Adapter nimmt Bereiche deshalb nur aus `BlockDescriptor.span` und ersetzt immer ganze Blöcke.
8. **Undo-Granularität.** ADR-001 legt Undo beim Host fest. Damit ein Undo die IDs zurückbringt, muss der Host den strukturellen Edit invertieren (Lücke 1a) und nicht nur Bytes zurückschreiben. Sonst greift nur der Digest-Abgleich (1b).

## Umsetzung

1. Erledigt: `reconcile` mit Inhaltsabgleich, `BlockDelta.moved`, `BlockDescriptor.headingLevel`, Tests in `BlockIdentityTests`.
2. `StructuralEdit` mit der Byte-Logik aus `BlockSourceEdits`, Tests für Tausch, Abschnitt, Duplizieren, Undo.
3. `SectionOutline` aus `headingLevel` in `MarkdownSemantics`.
4. Skalentest der Session mit dem 2-MB-Buch aus PR 60, danach Entscheidung über den inkrementellen Parse.
5. Adapter: `MarkdownBlockEditorModel` über eine Session statt über `MarkdownDocumentModel` und `MarkdownPreparer`, zuerst hinter einem eigenen Initialisierer, damit der bisherige Weg baubar bleibt.

Quellrepos, App-Pins und Releases bleiben unverändert. Der Editor-Core liegt seit `5726f3a` in diesem Repository; Änderungen daran passieren hier, nicht in SwiftUI-MD.
