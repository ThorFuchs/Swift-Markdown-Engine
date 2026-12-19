// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR09C.3b: localized spoken and navigation strings of the native
/// renderer. Built-in tables only (English, German); a value type so the
/// selected language is part of preparation identity. Unsupported
/// languages fall back to English explicitly.
public struct SemanticAccessibilityStrings: Sendable, Hashable {
    public enum Language: String, Sendable, Hashable, CaseIterable {
        case english = "en"
        case german = "de"
    }

    public let language: Language

    public init(_ language: Language) { self.language = language }

    /// Select by BCP-47/POSIX identifier (`de`, `de_CH`, `de-AT`, `en_US`).
    public init(localeIdentifier: String) {
        // Language subtag only: `de`, `de_CH`, `de-AT`, `de_DE@calendar=…`.
        let code = localeIdentifier.split(whereSeparator: { "_-@.".contains($0) }).first
            .map { $0.lowercased() } ?? ""
        self.language = Language(rawValue: code) ?? .english
    }

    private var de: Bool { language == .german }

    public static let english = Self(.english)

    // MARK: Block and inline semantics (NR09C.2)

    package func describe(_ value: SemanticBlockAccessibility) -> String? {
        switch value {
        case .heading:
            // The header trait and level carry it; the text is the label.
            return nil
        case .list(let ordered, let items, let checked, let unchecked):
            let tasks = checked + unchecked
            if de {
                var text = "\(ordered ? "Nummerierte Liste" : "Liste"), \(count(items, "Eintrag", "Einträge"))"
                if tasks > 0 { text += ", \(checked) von \(tasks) Aufgaben erledigt" }
                return text
            }
            var text = "\(ordered ? "Numbered list" : "List"), \(count(items, "item", "items"))"
            if tasks > 0 { text += ", \(checked) of \(tasks) tasks done" }
            return text
        case .table(let rows, let columns, _):
            return de
                ? "Tabelle, \(count(rows, "Zeile", "Zeilen")), \(count(columns, "Spalte", "Spalten"))"
                : "Table, \(count(rows, "row", "rows")), \(count(columns, "column", "columns"))"
        case .displayFormula(let source):
            return "\(de ? "Formel" : "Formula"), \(spoken(source))"
        }
    }

    package func describe(_ value: SemanticInlineAccessibility) -> String {
        switch value {
        case .formula(let source): return "\(de ? "Formel" : "Formula"), \(spoken(source))"
        case .image(let alt):
            let image = de ? "Bild" : "Image"
            return alt.isEmpty ? image : "\(image), \(alt)"
        }
    }

    /// NR09C.4: position of a table cell, read after the cell's own text.
    package func describe(_ cell: SemanticTableCellAccessibility) -> String {
        if cell.isHeader {
            return de ? "Spaltenüberschrift, Spalte \(cell.column)" : "Column header, column \(cell.column)"
        }
        let position = de ? "Zeile \(cell.row), Spalte \(cell.column)" : "row \(cell.row), column \(cell.column)"
        guard let header = cell.columnHeader else {
            return de ? position : "Row \(cell.row), column \(cell.column)"
        }
        return "\(header), \(position)"
    }

    /// NR09C.4: spoken label of a list item marker: position, the author's
    /// counter when it differs from the position, and the task state.
    public func listItem(position: Int, of count: Int, counter: String?, checked: Bool?) -> String {
        let item = de ? "Eintrag" : "Item"
        let range = de ? "\(position) von \(count)" : "\(position) of \(count)"
        var text = "\(item) \(range)"
        let shown = counter?.trimmingCharacters(in: CharacterSet(charactersIn: ".)").union(.whitespaces))
        if let shown, !shown.isEmpty, shown != String(position) {
            text = "\(item) \(shown), \(range)"
        }
        if let checked { text += ", \(task(checked: checked))" }
        return text
    }

    public func linkAction(_ text: String) -> String { "\(de ? "Link öffnen" : "Open link"), \(text)" }

    // MARK: Markers, rules and endnotes

    public func task(checked: Bool) -> String {
        de ? (checked ? "Erledigte Aufgabe" : "Offene Aufgabe")
           : (checked ? "Checked task" : "Unchecked task")
    }
    public var thematicBreak: String { de ? "Trennlinie" : "Thematic break" }
    public func footnote(number: Int) -> String { "\(de ? "Fußnote" : "Footnote") \(number)" }
    public func backlink(number: Int, ordinal: Int, of count: Int) -> String {
        if de {
            return count > 1 ? "Zurück zu Verweis \(ordinal) von Fußnote \(number)"
                             : "Zurück zum Verweis von Fußnote \(number)"
        }
        return count > 1 ? "Back to reference \(ordinal) of footnote \(number)"
                         : "Back to reference of footnote \(number)"
    }

    // MARK: Reader navigation

    public var readerDocument: String { de ? "Dokument" : "Document" }
    /// `ordinal` is nil when the level has a single quote.
    public func readerQuote(ordinal: Int?) -> String {
        let quote = de ? "Zitat" : "Quote"
        return ordinal.map { "\(quote) \($0)" } ?? quote
    }
    public func readerItem(marker: String) -> String { (de ? "Eintrag " : "Item ") + marker }
    public func readerItem(number: Int) -> String { "\(de ? "Eintrag" : "Item") \(number)" }
    public var readerBack: String { de ? "Zurück" : "Back" }
    public var readerBackToParent: String { de ? "Zurück zur übergeordneten Ebene" : "Back to parent" }
    public var readerReturnHint: String {
        de ? "Zu dieser Leseebene zurückkehren" : "Return to this reading level"
    }
    public var readerFocusOn: String { de ? "Fokussieren auf" : "Focus on" }
    public var readerFocusHint: String { de ? "In voller Lesebreite lesen" : "Read at the full reader width" }
    public var readerFocusRefused: String {
        de ? "Dieser Fokus konnte nicht geöffnet werden. Die aktuelle Leseebene bleibt erhalten."
           : "This focus could not be opened. Current reading level retained."
    }
    public var readerUnavailable: String {
        de ? "Vorbereitete Leseebene nicht verfügbar" : "Prepared reading level unavailable"
    }

    // MARK: Preparation status (NR09C.4)

    public var preparingDocument: String { de ? "Markdown wird vorbereitet…" : "Preparing Markdown…" }
    public var preparationFailed: String {
        de ? "Markdown konnte nicht vorbereitet werden" : "Markdown preparation failed"
    }
    public var sourcePreviewTruncated: String {
        de ? "Quellvorschau gekürzt; die ursprüngliche Anfrage bleibt erhalten."
           : "Source preview truncated; original request retained."
    }
    public var originalSourceRetained: String { de ? "Original-Markdown erhalten" : "Original Markdown retained" }
    public var sequenceUnavailable: String {
        de ? "Vorbereitete Blockfolge nicht verfügbar" : "Prepared block sequence unavailable"
    }

    private func spoken(_ source: String) -> String {
        source.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func count(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }
}
