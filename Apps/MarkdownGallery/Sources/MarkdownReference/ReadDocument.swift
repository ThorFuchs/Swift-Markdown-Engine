// SPDX-License-Identifier: Apache-2.0
public import MarkdownSemantics
import MarkdownSession
public import SwiftUIMDCore

/// A Markdown source as the engine reads it, ready for `MarkdownView`.
///
/// One parse serves everything. It works outside the main actor, and on Linux, where the tests read every example.
public struct ReadDocument: Sendable {
    /// The blocks for the native view.
    public let prepared: PreparedMarkdownDocument
    /// The fields of the front matter in their order. The native view shows only the text below them.
    public let fields: [FrontMatter.Field]
    /// Formulas, diagrams, pictures, links and headings.
    public let occurrences: [Occurrence]
    /// The block of each heading by the name that links use, such as `the-second-part`.
    public let headings: [String: PreparedNodeID]

    public init(_ source: String) throws {
        let snapshot = try DocumentSnapshot.read(
            SourceText(source), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        prepared = try snapshot.prepared()
        fields = snapshot.frontMatter?.fields ?? []
        occurrences = snapshot.occurrences
        let names = snapshot.occurrences.compactMap { occurrence -> String? in
            if case .heading(_, let anchor) = occurrence.kind { anchor } else { nil }
        }
        headings = Dictionary(zip(names, Self.headings(in: prepared.blocks))) { first, _ in first }
    }

    /// The addresses of the pictures in the source.
    public var pictures: Set<String> {
        Set(occurrences.filter { $0.kind == .image }.map(\.payload))
    }

    /// The headings in document order. Those in footnotes have no name to link to.
    private static func headings(in blocks: [PreparedBlock]) -> [PreparedNodeID] {
        blocks.flatMap { block -> [PreparedNodeID] in
            switch block.content {
            case .heading: [block.id]
            case .quote(let blocks): headings(in: blocks)
            case .list(let list): list.items.flatMap { headings(in: $0.blocks) }
            default: []
            }
        }
    }
}
