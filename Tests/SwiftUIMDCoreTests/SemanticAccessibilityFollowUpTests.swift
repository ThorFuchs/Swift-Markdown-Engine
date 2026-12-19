// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private let followUpTable = """
| Name | **Price** |  |
| - | - | - |
| Tea | 3 | x |
| Coffee | 4 | y |
"""

@Test func nr09c4TableCellsCarryTypedPositionAndColumnHeader() throws {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(followUpTable))
    guard case .table(let table) = try #require(display.blocks.first).content else {
        Issue.record("Expected table"); return
    }
    let cells = table.cellAccessibility
    #expect(cells.count == 9)
    let header = table.rows[0].cells, body = table.rows[2].cells
    #expect(cells[header[0].id] == .init(row: 1, column: 1, isHeader: true, columnHeader: nil))
    #expect(cells[header[2].id] == .init(row: 1, column: 3, isHeader: true, columnHeader: nil))
    // Plain text of the header cell, not its Markdown source.
    #expect(cells[body[1].id] == .init(row: 3, column: 2, isHeader: false, columnHeader: "Price"))
    #expect(cells[body[0].id] == .init(row: 3, column: 1, isHeader: false, columnHeader: "Name"))
    // An empty header cell yields no spoken header, never an empty name.
    #expect(cells[body[2].id] == .init(row: 3, column: 3, isHeader: false, columnHeader: nil))
}

@Test func nr09c4SpokenHeaderNamesAreBounded() throws {
    let long = String(repeating: "h", count: 300)
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare("| \(long) |\n| - |\n| v |\n"))
    guard case .table(let table) = try #require(display.blocks.first).content else {
        Issue.record("Expected table"); return
    }
    let body = try #require(table.cellAccessibility[table.rows[1].cells[0].id])
    #expect(body.columnHeader?.count == TableDisplayProjection.maximumSpokenHeaderLength)
}

@Test func nr09c4CellListItemAndStatusStringsAreLocalized() {
    let en = SemanticAccessibilityStrings.english, de = SemanticAccessibilityStrings(.german)
    let price = SemanticTableCellAccessibility(row: 3, column: 2, isHeader: false, columnHeader: "Price")
    let bare = SemanticTableCellAccessibility(row: 2, column: 1, isHeader: false, columnHeader: nil)
    let head = SemanticTableCellAccessibility(row: 1, column: 2, isHeader: true, columnHeader: nil)
    #expect(en.describe(price) == "Price, row 3, column 2")
    #expect(de.describe(price) == "Price, Zeile 3, Spalte 2")
    #expect(en.describe(bare) == "Row 2, column 1")
    #expect(de.describe(bare) == "Zeile 2, Spalte 1")
    #expect(en.describe(head) == "Column header, column 2")
    #expect(de.describe(head) == "Spaltenüberschrift, Spalte 2")

    #expect(en.listItem(position: 2, of: 5, counter: nil, checked: nil) == "Item 2 of 5")
    #expect(de.listItem(position: 2, of: 5, counter: nil, checked: nil) == "Eintrag 2 von 5")
    // A counter equal to the position is not repeated; a different one is kept.
    #expect(en.listItem(position: 2, of: 5, counter: "2.", checked: nil) == "Item 2 of 5")
    #expect(en.listItem(position: 1, of: 3, counter: "7)", checked: nil) == "Item 7, 1 of 3")
    #expect(de.listItem(position: 1, of: 3, counter: "7.", checked: nil) == "Eintrag 7, 1 von 3")
    #expect(en.listItem(position: 1, of: 2, counter: nil, checked: true) == "Item 1 of 2, Checked task")
    #expect(de.listItem(position: 2, of: 2, counter: nil, checked: false) == "Eintrag 2 von 2, Offene Aufgabe")

    #expect(en.preparingDocument == "Preparing Markdown…")
    #expect(de.preparingDocument == "Markdown wird vorbereitet…")
    #expect(en.preparationFailed == "Markdown preparation failed")
    #expect(de.preparationFailed == "Markdown konnte nicht vorbereitet werden")
    #expect(en.sourcePreviewTruncated == "Source preview truncated; original request retained.")
    #expect(de.sourcePreviewTruncated == "Quellvorschau gekürzt; die ursprüngliche Anfrage bleibt erhalten.")
    #expect(en.originalSourceRetained == "Original Markdown retained")
    #expect(de.originalSourceRetained == "Original-Markdown erhalten")
    #expect(en.sequenceUnavailable == "Prepared block sequence unavailable")
    #expect(de.sequenceUnavailable == "Vorbereitete Blockfolge nicht verfügbar")
}

/// No user-visible text of the native renderer is looked up as a host
/// bundle key; every literal goes through the built-in tables.
@Test func nr09c4NativeRendererHasNoLocalizedStringKeyLiterals() throws {
    let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/SwiftUIMD")
    let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "swift" }
    #expect(!files.isEmpty)
    let patterns = ["Text(\"", "Label(\"", "ProgressView(\"", "Button(\"", "accessibilityLabel(\"",
                    "accessibilityHint(\"", "accessibilityValue(\""]
    var offenders: [String] = []
    for file in files {
        let text = try String(contentsOf: file, encoding: .utf8)
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if patterns.contains(where: { line.contains($0) }) {
                offenders.append("\(file.lastPathComponent):\(index + 1)")
            }
        }
    }
    #expect(offenders == [])
}
