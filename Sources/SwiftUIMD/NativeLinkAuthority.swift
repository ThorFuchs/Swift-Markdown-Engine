// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// NR09C.1 host authority for Markdown links (owner decision 2026-12-09).
/// The renderer never opens a URL. Only occurrences this authority admits at
/// preparation become activatable, and activation reaches only `activate`.
@MainActor
public protocol NativeLinkAuthority: AnyObject {
    /// Decide once per prepared revision. Refused links stay inert text.
    func admits(_ link: SemanticLinkOccurrence) -> Bool
    /// Called for an admitted occurrence of the current revision only.
    func activate(_ link: SemanticLinkOccurrence)
}

/// Revision-scoped link grants of one semantic plan. Each admitted link is
/// bound to an opaque internal token; tokens carry no destination.
@MainActor
package struct NativeSemanticLinks {
    package static let tokenScheme = "swiftuimd-link"
    package static let maximumOccurrences = 512

    package let revision: UUID
    /// Admitted occurrences in document order.
    package let admitted: [SemanticLinkOccurrence]
    /// Refused occurrences: invalid destination, host refusal or budget.
    package let refused: [SemanticLinkOccurrence]
    let authority: (any NativeLinkAuthority)?
    let tokensByRun: [PreparedNodeID: URL]
    let occurrenceByToken: [URL: SemanticLinkOccurrence]
    /// 0.2.0 (P0-3): a block view that kept its presentation across
    /// revisions activates the occurrence in the current revision.
    var rebase: NativeSemanticRebase? = nil

    package static func prepare(authority: (any NativeLinkAuthority)?,
                               plan: SemanticCompoundCompositionPlan) -> NativeSemanticLinks {
        var admitted: [SemanticLinkOccurrence] = []
        var refused: [SemanticLinkOccurrence] = []
        var tokensByRun: [PreparedNodeID: URL] = [:]
        var occurrenceByToken: [URL: SemanticLinkOccurrence] = [:]
        for occurrence in plan.linkOccurrences {
            // Invalid destinations and the budget refuse before the host is asked.
            guard let authority, occurrence.url != nil,
                  admitted.count < maximumOccurrences, authority.admits(occurrence),
                  let token = URL(string: "\(tokenScheme)://\(plan.revision.uuidString)/\(admitted.count)")
            else { refused.append(occurrence); continue }
            admitted.append(occurrence)
            occurrenceByToken[token] = occurrence
            for run in occurrence.runIDs { tokensByRun[run] = token }
        }
        return .init(revision: plan.revision, admitted: admitted, refused: refused,
                     authority: admitted.isEmpty ? nil : authority,
                     tokensByRun: tokensByRun, occurrenceByToken: occurrenceByToken)
    }

    /// The token of an admitted run, if any.
    package func token(forRun id: PreparedNodeID) -> URL? { tokensByRun[id] }

    /// Route an activation: own tokens of this revision reach the host
    /// authority; everything else is discarded, never opened by the system.
    @discardableResult
    package func route(_ url: URL) -> OpenURLAction.Result {
        guard let occurrence = occurrenceByToken[url], let authority else { return .discarded }
        authority.activate(rebase?.apply(occurrence) ?? occurrence)
        return .handled
    }
}

/// 0.2.0 (P0-3): maps the IDs of a block view's kept presentation (an
/// earlier revision with the same block content key) to the block's IDs
/// in the current revision. Updated without republishing the view.
@MainActor
package final class NativeSemanticRebase {
    package private(set) var from: PreparedNodeID?
    package private(set) var to: PreparedNodeID?

    package init() {}

    package func set(from old: PreparedNodeID?, to new: PreparedNodeID?) {
        if old == new { from = nil; to = nil } else { from = old; to = new }
    }

    package func apply(_ occurrence: SemanticLinkOccurrence) -> SemanticLinkOccurrence? {
        guard let from, let to else { return nil }
        return occurrence.rebased(from: from, to: to)
    }
}

package enum NativeSemanticLinkError: Error, Equatable, Sendable {
    /// Link grants of another revision are never rebound.
    case foreignRevision
}

extension View {
    /// NR09C.1: every activation inside a semantic presentation is routed
    /// here. Own tokens reach the host authority; any other URL is
    /// discarded. The system never opens a URL on the renderer's behalf.
    func nativeSemanticLinkRouting(_ links: NativeSemanticLinks?,
                                   notes: NativeSemanticNotes? = nil) -> some View {
        environment(\.openURL, OpenURLAction { url in
            MainActor.assumeIsolated {
                // NR09C.3: own note tokens navigate in-document first.
                if let handled = notes?.route(url) { return handled }
                return links?.route(url) ?? .discarded
            }
        })
        .environment(\.nativeSemanticNotes, notes)
    }
}
