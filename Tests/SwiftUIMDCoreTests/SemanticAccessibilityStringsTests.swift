// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

@Test func nr09c3bLocalizedStringsCoverEverySpokenAndNavigationText() throws {
    typealias S = SemanticAccessibilityStrings
    #expect(S(localeIdentifier: "de").language == .german)
    #expect(S(localeIdentifier: "de_CH").language == .german)
    #expect(S(localeIdentifier: "de-AT").language == .german)
    #expect(S(localeIdentifier: "en_US").language == .english)
    // Unsupported languages fall back to English explicitly.
    #expect(S(localeIdentifier: "fr_FR").language == .english)
    #expect(S(localeIdentifier: "").language == .english)

    let en = S.english, de = S(.german)
    let list = SemanticBlockAccessibility.list(ordered: false, items: 3, checkedTasks: 1, uncheckedTasks: 1)
    #expect(en.describe(list) == "List, 3 items, 1 of 2 tasks done")
    #expect(de.describe(list) == "Liste, 3 Einträge, 1 von 2 Aufgaben erledigt")
    #expect(de.describe(.list(ordered: true, items: 1, checkedTasks: 0, uncheckedTasks: 0))
        == "Nummerierte Liste, 1 Eintrag")
    #expect(de.describe(.table(rows: 3, columns: 2, headerRows: 1)) == "Tabelle, 3 Zeilen, 2 Spalten")
    #expect(de.describe(.table(rows: 1, columns: 1, headerRows: 1)) == "Tabelle, 1 Zeile, 1 Spalte")
    #expect(de.describe(.displayFormula(source: " a+b\n")) == "Formel, a+b")
    #expect(de.describe(.heading(level: 1)) == nil)
    #expect(de.describe(.formula(source: "x^2")) == "Formel, x^2")
    #expect(de.describe(.image(alt: "Diagramm")) == "Bild, Diagramm")
    #expect(de.describe(.image(alt: "")) == "Bild")
    #expect(de.linkAction("Anleitung") == "Link öffnen, Anleitung")
    #expect(en.task(checked: true) == "Checked task" && en.task(checked: false) == "Unchecked task")
    #expect(de.task(checked: true) == "Erledigte Aufgabe" && de.task(checked: false) == "Offene Aufgabe")
    #expect(en.thematicBreak == "Thematic break" && de.thematicBreak == "Trennlinie")
    #expect(en.footnote(number: 3) == "Footnote 3" && de.footnote(number: 3) == "Fußnote 3")
    #expect(de.backlink(number: 1, ordinal: 2, of: 2) == "Zurück zu Verweis 2 von Fußnote 1")
    #expect(de.backlink(number: 2, ordinal: 1, of: 1) == "Zurück zum Verweis von Fußnote 2")

    #expect(en.readerDocument == "Document" && de.readerDocument == "Dokument")
    #expect(en.readerQuote(ordinal: nil) == "Quote" && en.readerQuote(ordinal: 2) == "Quote 2")
    #expect(de.readerQuote(ordinal: nil) == "Zitat" && de.readerQuote(ordinal: 2) == "Zitat 2")
    #expect(en.readerItem(marker: "3.") == "Item 3." && de.readerItem(marker: "3.") == "Eintrag 3.")
    #expect(en.readerItem(number: 4) == "Item 4" && de.readerItem(number: 4) == "Eintrag 4")
    #expect(de.readerBack == "Zurück")
    #expect(de.readerBackToParent == "Zurück zur übergeordneten Ebene")
    #expect(de.readerReturnHint == "Zu dieser Leseebene zurückkehren")
    #expect(de.readerFocusOn == "Fokussieren auf")
    #expect(de.readerFocusHint == "In voller Lesebreite lesen")
    #expect(de.readerFocusRefused
        == "Dieser Fokus konnte nicht geöffnet werden. Die aktuelle Leseebene bleibt erhalten.")
    #expect(de.readerUnavailable == "Vorbereitete Leseebene nicht verfügbar")
    #expect(en.readerFocusRefused == "This focus could not be opened. Current reading level retained.")
    #expect(en.readerUnavailable == "Prepared reading level unavailable")

    // English is the established text: the existing static API is unchanged.
    #expect(SemanticAccessibilityText.describe(list) == en.describe(list))
    #expect(SemanticAccessibilityText.backlink(number: 1, ordinal: 2, of: 2)
        == en.backlink(number: 1, ordinal: 2, of: 2))
    #expect(Set(S.Language.allCases) == [.english, .german])
}
