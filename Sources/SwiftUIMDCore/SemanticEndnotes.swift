// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

/// Pinned-producer resolved reference number plus actual occurrence identity.
/// Backlinks target reference IDs, not inferred labels or source offsets.
package struct SemanticEndnoteReference: Equatable, Sendable {
    package let id: PreparedNodeID
    package let number: Int
    package let definitionID: PreparedNodeID
}

package struct SemanticEndnote: Sendable {
    package let id: PreparedNodeID
    package let number: Int
    package let label: String
    package let blocks: [BlockDisplayProjection]
    package let referenceIDs: [PreparedNodeID]
}

/// Read-only endnote projection. The original prepared document and source
/// remain intact. Rendering, routing and editor navigation are separate.
package struct SemanticEndnoteIndex: Sendable {
    package let revision: UUID
    package let bodyBlockIDs: [PreparedNodeID]
    package let notes: [SemanticEndnote]
    private let references: [PreparedNodeID: SemanticEndnoteReference]

    package func reference(for id: PreparedNodeID) -> SemanticEndnoteReference? { references[id] }
    package func note(number: Int) -> SemanticEndnote? {
        guard number > 0, number <= notes.count else { return nil }
        return notes[number - 1]
    }

    /// The exact pinned cmark producer appends referenced definitions
    /// in resolved-number order and replaces reference literals by their
    /// decimal number. Validate that structural boundary; never match
    /// labels, source substrings or HTML anchors.
    package static func prepare(_ display: PreparedDisplayDocument) -> Self? {
        let raw = display.document.blocks
        guard raw.map(\.id) == display.blocks.map(\.id) else { return nil }
        let enabled = display.document.configuration.options.contains(.footnotes)
        var body: [PreparedBlock] = []
        var definitions: [(id: PreparedNodeID, label: String, blocks: [PreparedBlock])] = []
        for block in raw {
            guard block.id.revision == display.revision else { return nil }
            switch block.content {
            case .footnoteDefinition(let label, let blocks):
                guard enabled, !label.isEmpty else { return nil }
                definitions.append((block.id, label, blocks))
            default:
                // The pinned producer's actual definitions form a suffix.
                guard definitions.isEmpty else { return nil }
                body.append(block)
            }
        }

        var references: [PreparedNodeID: SemanticEndnoteReference] = [:]
        var backrefs = Array(repeating: [PreparedNodeID](), count: definitions.count)
        func inlines(_ values: [PreparedInline]) -> Bool {
            for run in values {
                if case .footnoteReference(let literal) = run.content {
                    guard enabled, run.id.revision == display.revision,
                          let first = literal.utf8.first, (49...57).contains(first),
                          literal.utf8.allSatisfy({ (48...57).contains($0) }),
                          let number = Int(literal), number > 0, number <= definitions.count,
                          String(number) == literal else { return false }
                    let ref = SemanticEndnoteReference(id: run.id, number: number,
                        definitionID: definitions[number - 1].id)
                    guard references.updateValue(ref, forKey: run.id) == nil else { return false }
                    backrefs[number - 1].append(run.id)
                }
                // Image alt is a label, not a displayed reference
                // occurrence; do not fabricate navigation for it.
            }
            return true
        }

        func collect(_ blocks: [PreparedBlock]) -> Bool {
            for block in blocks {
                guard block.id.revision == display.revision else { return false }
                switch block.content {
                case .paragraph(let values), .heading(_, let values):
                    guard inlines(values) else { return false }
                case .quote(let children):
                    guard collect(children) else { return false }
                case .list(let list):
                    for item in list.items {
                        guard collect(item.blocks) else { return false }
                    }
                case .table(let table):
                    for row in table.rows {
                        for cell in row.cells {
                            guard inlines(cell.content) else { return false }
                        }
                    }
                case .footnoteDefinition:
                    // The pinned producer moves actual definitions to
                    // the root suffix, not inside ordinary block bodies.
                    return false
                default: break
                }
            }
            return true
        }
        guard collect(body) else { return nil }
        for definition in definitions {
            guard collect(definition.blocks) else { return nil }
        }

        let notes = definitions.enumerated().map { index, definition in
            SemanticEndnote(id: definition.id, number: index + 1, label: definition.label,
                blocks: definition.blocks.map {
                    BlockDisplayProjection($0, configuration: display.document.configuration)
                }, referenceIDs: backrefs[index])
        }
        return .init(revision: display.revision, bodyBlockIDs: body.map(\.id),
            notes: notes, references: references)
    }
}
