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
   - **Stand:** (b) ist umgesetzt. `BlockIdentity.reconcile` gleicht die geänderte Mitte zuerst nach Inhalt ab, danach nach Position und Art. Die Tests in `BlockIdentityTests` decken Abschnittstausch, Undo eines Verschiebens, Duplizieren mit anschließendem Verschieben, Verschieben mit gleichzeitiger Änderung und ein laufendes Render-Ticket ab. (a) ist ebenfalls umgesetzt: `MarkdownSession.apply(_ edit: StructuralEdit, base:)` mit `move`, `duplicate`, `delete` und `insert` nach `BlockID`. Die Session schreibt die Bytes selbst aus ihren Spans, behält Trenner, BOM und CRLF und übergibt `reconcile` die erwartete Reihenfolge. Damit behalten auch inhaltsgleiche Blöcke beim Abschnittstausch ihre ID, was der Digest-Abgleich allein nicht unterscheiden kann.
   - Akzeptanz: Abschnittstausch, Verschieben einer Mehrfachauswahl, Duplizieren mit anschließendem Verschieben und Undo eines Verschiebens behalten jede ID am Inhalt. `changed` ist leer, nur Reihenfolge ändert sich. Ein frischer Parse liefert dieselbe Semantik.
2. **Reihenfolge im Delta.** `BlockDelta` kennt `inserted`, `removed`, `changed` und `unchanged`, aber keine Bewegung. Der Editor muss die neue Reihenfolge sonst aus `snapshot.blocks` rekonstruieren. Umgesetzt: `BlockDelta.moved` nennt die kleinste Menge von Blöcken, deren relative Lage sich geändert hat (Komplement einer längsten aufsteigenden Teilfolge, `BlockOrder.moved`). Die neue Ordnung ist die Blockfolge des Snapshots.
3. **Überschriftenebene im Deskriptor.** `SectionOutline` braucht die Ebene jeder Überschrift. `BlockDescriptor` hat nur `kind == .heading`. Umgesetzt: `BlockDescriptor.headingLevel` (ATX und Setext). Eine gemeinsame `SectionOutline` in `MarkdownSemantics` folgt mit dem Adapter.
4. **Vollständiger Parse je Revision.** Die Session parst bei jedem Edit die ganze Quelle (AS-BUILT, Grenze 4). `SessionScaleTests` misst im 2-MB-Buch des Editors (4.650 Blöcke, Release, Linux x86_64):

   | Schritt | vorher | nach dem Fix |
   |---|---|---|
   | `open` | 833 ms | 182 ms |
   | Textedit in der Mitte | 830 ms | 129 ms |
   | Abschnitt verschieben (`StructuralEdit`) | 890 ms | 133 ms |
   | `nativePreparation()` danach, 4.650 Blöcke übernommen | 73 ms | 72 ms |

   Davon entfallen 47 ms auf den SwiftGFM-Parse und 5 ms auf die Projektion. Der Rest lag im Aufbau des Snapshots: Er kopierte den Parsertext für jeden Block neu und lief für die Zeilenzahl über `String.UTF8View`, also quadratisch. Der Fix kopiert einmal. Der Editor allein braucht 22 bis 36 ms für die fensterweise Neuvorbereitung. Die Session liegt also noch um das Vier- bis Sechsfache darüber, blockiert aber den Main Actor nicht. Umgesetzt (#11): Block-Digests werden für bytegleiche Präfix- und Suffix-Blöcke übernommen, der Quell-Digest wird erst bei Bedarf berechnet; ein Edit im 2-MB-Buch sinkt im gepaarten Release-Lauf von 85–88 ms auf 64–67 ms Median, bei weiterhin vollständigem Parse (Zahlen und Paritätstests in `AS-BUILT.md`, Grenze 4). Der fensterweise Parse bleibt offen: Der Snapshot gibt den ganzen SwiftGFM-Baum weiter.
5. **Vorbereitung je Block.** Geschlossen mit `25417d9`: `MarkdownSession.nativePreparation()` bereitet aus dem Session-Parse vor und übernimmt jeden Block, dessen `BlockID` und `BlockContentKey` gleich bleiben. Die Übernahme hängt an der ID. Seit Lücke 1 geschlossen ist, werden auch verschobene Blöcke übernommen (im Skalentest alle 4.650).
6. **Knotenbudget.** Ein dichtes 2-MB-Dokument überschreitet `maximumNodes` (100.000). Geschlossen: `SessionEditorBackend` wendet einen Edit und die Vorbereitung in einem Schritt an. Lässt sich die neue Fassung nicht vorbereiten, gilt wieder die alte Revision mit ihrer Nummer und ihren IDs, der Editor meldet `commitFailed` und behält den Entwurf, und die Bearbeitung geht weiter (`SessionEditorTests`). Vorher stand die Session schon auf der neuen Fassung, und jeder weitere Edit scheiterte an der veralteten Basis. Das Limit selbst bleibt.
7. **Koordinaten des Entwurfs.** Der Editor rechnet in UTF-8-Offsets eines `String`. Wenn der Host die Datei mit BOM oder CRLF anders dekodiert, weichen sie von Originalbytes ab. Der Adapter nimmt Bereiche deshalb nur aus `BlockDescriptor.span` und ersetzt immer ganze Blöcke.
8. **Undo-Granularität.** ADR-001 legt Undo beim Host fest. Damit ein Undo die IDs zurückbringt, muss der Host den strukturellen Edit invertieren (Lücke 1a) und nicht nur Bytes zurückschreiben. Sonst greift nur der Digest-Abgleich (1b). Für das Zurückholen einer Revision gibt es `MarkdownBlockEditorModel.replace(with: MarkdownBlockEditorRevision)`.
9. **Blöcke ohne Session-ID.** `nativePreparation()` kennt für vorbereitete Blöcke, die der Snapshot nicht listet, keine `BlockID`. Der Editor gibt ihnen eigene IDs aus einem getrennten Bereich, aber bei jeder Revision neue.
10. **Strukturbefehle des Editors.** Geschlossen: `MarkdownStructuralEditorBackend` nimmt `MarkdownBlockStructuralEdit` (`move`, `duplicate`, `delete`) über die Identitäten des Backends. `SessionEditorBackend` setzt ihn auf `MarkdownSession.apply(_:base:)` mit `StructuralEdit` um. Der Editor schickt Verschieben, Duplizieren und Löschen dorthin, wenn jeder beteiligte Block eine Backend-Identität hat, sonst wie bisher als Byte-Edit. Damit wandern auch inhaltsgleiche Blöcke mit ihrem Inhalt, und der Fokus bleibt auf dem verschobenen Block (`SessionEditorTests`: Abschnittstausch mit gleichem Absatz, Verschieben am Zwilling vorbei, BOM und CRLF).

## Umsetzung

1. Erledigt: `reconcile` mit Inhaltsabgleich und Reihenfolge-Hinweisen, `BlockDelta.moved`, `BlockDescriptor.headingLevel` (`BlockIdentityTests`).
2. Erledigt: `StructuralEdit` in der Session (`BlockLayout`), Tests für Abschnittstausch mit gleichen Blöcken, BOM und CRLF, Duplizieren, Löschen, Einfügen, ungültige Läufe und veraltete Basis.
3. Erledigt: Skalentest der Session (`SessionScaleTests`) und Fix des quadratischen Snapshot-Aufbaus.
4. Erledigt: Adapter. `SwiftUIMDEditorCore` hat `MarkdownBlockEditorBackend` mit `MarkdownPreparerBackend` als bisherigem Weg. Das neue Produkt `MarkdownSessionEditing` liefert `SessionEditorBackend` über eine Session. `MarkdownBlockEditorModel(revision:backend:)` übernimmt die Session-IDs als Zeilen-IDs. `MarkdownBlockEditorModel(document:)` bleibt unverändert (`SessionEditorTests`).
5. Erledigt: Lücke 10, Strukturbefehle mit Absicht.
6. Offen: `SectionOutline` aus `headingLevel` in `MarkdownSemantics`, Lücken 4 und 9.

Quellrepos, App-Pins und Releases bleiben unverändert. Der Editor-Core liegt seit `5726f3a` in diesem Repository; Änderungen daran passieren hier, nicht in SwiftUI-MD.
