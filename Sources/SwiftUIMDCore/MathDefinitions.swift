// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The formulas of one document that define macros for the formulas after
/// them (`\gdef`, `\xdef`, `\global`), in document order.
///
/// A formula's artwork depends on them, although its own block did not
/// change. This only selects the sources; the math engine reads the TeX.
package struct MathDefinitions: Sendable {
    /// Definitions after the first 256 are not passed on, so a document of
    /// definitions cannot make every formula replay all of them.
    package static let maximumCount = 256

    private var entries: [(path: [Int], source: String)] = []

    package static let empty = MathDefinitions()

    private init() {}

    package init(_ document: PreparedMarkdownDocument) {
        // One pass over the source spares most documents the walk.
        guard Self.mayDefine(document.source) else { return }
        for block in document.blocks { visit(block) }
    }

    package var isEmpty: Bool { entries.isEmpty }

    /// The defining formulas before the node, in document order.
    package func sources(before node: PreparedNodeID) -> [String] {
        guard !entries.isEmpty else { return [] }
        return entries.prefix { $0.path.lexicographicallyPrecedes(node.path) }.map(\.source)
    }

    /// Whether TeX holds a command that KaTeX keeps beyond the formula.
    static func mayDefine(_ tex: String) -> Bool {
        ["\\gdef", "\\xdef", "\\global"].contains { tex.contains($0) }
    }

    private mutating func add(_ source: String, at id: PreparedNodeID) {
        guard entries.count < Self.maximumCount, Self.mayDefine(source) else { return }
        entries.append((id.path, source))
    }

    private mutating func visit(_ inlines: [PreparedInline]) {
        for inline in inlines {
            if case .mathInline(let formula) = inline.content { add(formula.literal, at: inline.id) }
        }
    }

    private mutating func visit(_ block: PreparedBlock) {
        switch block.content {
        case .paragraph(let content), .heading(_, let content): visit(content)
        case .quote(let blocks), .footnoteDefinition(_, let blocks): for block in blocks { visit(block) }
        case .list(let list): for item in list.items { for block in item.blocks { visit(block) } }
        case .table(let table):
            for row in table.rows { for cell in row.cells { visit(cell.content) } }
        case .code(let code):
            if RichArtifactSource(code: code, admission: .standard)?.kind == .mathDisplay {
                add(code.literal, at: block.id)
            }
        case .mathDisplay(let formula): add(formula.literal, at: block.id)
        case .thematicBreak, .opaque: break
        }
    }
}
