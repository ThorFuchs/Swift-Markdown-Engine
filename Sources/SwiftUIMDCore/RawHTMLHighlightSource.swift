// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Literal display input from a typed HTML node, not an executable HTML
/// fragment, a synthetic fenced code block or an I/O request.
public struct RawHTMLHighlightSource: Sendable, Equatable {
    public enum Placement: Sendable, Equatable { case block, inline }
    public let id: PreparedNodeID
    public let placement: Placement
    public let source: String
    public static let language = "xml"

    /// Independently validate the exact literal, identity, grammar and
    /// bounded complete scope-run partition. This grants no HTML authority.
    public func admits(_ value: PreparedCodeHighlight) -> Bool {
        guard id == value.id, value.language == Self.language,
              source.utf8.count <= 16 * 1024,
              source.utf8.elementsEqual(value.source.utf8), value.runs.count <= 8193 else { return false }
        var remaining = source.utf8.count
        for run in value.runs {
            let count = run.text.utf8.count
            guard count > 0, count <= remaining, run.scopes.count <= 32,
                  run.scopes.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 128 }) else { return false }
            remaining -= count
        }
        return remaining == 0 && value.runs.map(\.text).joined().utf8.elementsEqual(source.utf8)
    }
}

package struct RawHTMLHighlightInventory: Sendable {
    package let revision: UUID
    package let sources: [RawHTMLHighlightSource]
    private let byID: [PreparedNodeID: RawHTMLHighlightSource]

    package func source(for id: PreparedNodeID) -> RawHTMLHighlightSource? { byID[id] }

    /// Traverse actual typed blocks/inlines, including table cells and
    /// retained endnote bodies. Never scan ordinary text, a code fence,
    /// image-alt label or opaque custom content for HTML delimiters.
    package static func prepare(_ display: PreparedDisplayDocument) -> Self? {
        var sources: [RawHTMLHighlightSource] = []
        var byID: [PreparedNodeID: RawHTMLHighlightSource] = [:]
        func add(_ id: PreparedNodeID, placement: RawHTMLHighlightSource.Placement, source: String) -> Bool {
            guard id.revision == display.revision, byID[id] == nil else { return false }
            let input = RawHTMLHighlightSource(id: id, placement: placement, source: source)
            sources.append(input)
            byID[id] = input
            return true
        }
        func inlines(_ values: [PreparedInline]) -> Bool {
            for value in values {
                if case .opaque(.html(let source)) = value.content {
                    guard add(value.id, placement: .inline, source: source) else { return false }
                }
            }
            return true
        }
        func collect(_ blocks: [PreparedBlock]) -> Bool {
            for block in blocks {
                switch block.content {
                case .opaque(.html(let source)):
                    guard add(block.id, placement: .block, source: source) else { return false }
                case .paragraph(let values), .heading(_, let values):
                    guard inlines(values) else { return false }
                case .quote(let children), .footnoteDefinition(_, let children):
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
                default: break
                }
            }
            return true
        }
        guard collect(display.document.blocks) else { return nil }
        return .init(revision: display.revision, sources: sources, byID: byID)
    }
}
