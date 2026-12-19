// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR09C.1: one actual Markdown link of a semantic plan, from SwiftGFM's
/// typed link runs only (no autolink inference, HTML anchors or URL
/// scanning). Metadata only: an occurrence is never an activation grant.
public struct SemanticLinkOccurrence: Sendable, Hashable {
    /// First run of the link; stable within the revision.
    public let id: PreparedNodeID
    /// Every contiguous run of this link, in order.
    public let runIDs: [PreparedNodeID]
    /// The containing paragraph, heading or table block.
    public let blockID: PreparedNodeID
    /// Exact parser destination and title (empty when absent).
    public let destination: String
    public let title: String
    /// Concatenated display text of the runs.
    public let text: String
    /// Strictly parsed destination; nil means refused (not repaired).
    public let url: URL?
}

extension SemanticCompoundCompositionPlan {
    /// Link occurrences in document order. The caller applies its own budget.
    package var linkOccurrences: [SemanticLinkOccurrence] {
        var result: [SemanticLinkOccurrence] = []
        func inline(_ projection: InlineTextProjection, block: PreparedNodeID) {
            var open: (link: LinkReference, runs: [InlineDisplayRun])?
            func close() {
                guard let current = open, let first = current.runs.first else { return }
                result.append(.init(id: first.id, runIDs: current.runs.map(\.id), blockID: block,
                    destination: current.link.destination, title: current.link.title,
                    text: current.runs.map(\.text).joined(),
                    url: SemanticLinkOccurrence.strictURL(current.link.destination)))
                open = nil
            }
            for run in projection.runs {
                if let link = run.link, open?.link == link {
                    open?.runs.append(run)
                    continue
                }
                close()
                if let link = run.link { open = (link, [run]) }
            }
            close()
        }
        forEachLeafInDocumentOrder { entry in
            switch entry.block.content {
            case .paragraph(let text), .heading(_, let text): inline(text, block: entry.id)
            case .table(let table):
                for row in table.rows { for cell in row.cells { inline(cell.content, block: entry.id) } }
            default: break
            }
        }
        return result
    }
}

extension SemanticLinkOccurrence {
    /// Strict parse: no percent-repair of invalid characters, no empty URL.
    static func strictURL(_ destination: String) -> URL? {
        guard !destination.isEmpty else { return nil }
        return URL(string: destination, encodingInvalidCharacters: false)
    }
}
