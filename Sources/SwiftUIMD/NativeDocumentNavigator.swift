// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// NR09C.3: scroll anchor of one prepared block. Every semantic block view
/// carries `.id(NativeSemanticAnchor(blockID:))`, so a host that owns the
/// ScrollView can `scrollTo` it. Revision-scoped; never persisted.
public struct NativeSemanticAnchor: Hashable, Sendable {
    public let blockID: PreparedNodeID
    public init(blockID: PreparedNodeID) { self.blockID = blockID }
}

/// One in-document navigation the host is asked to perform.
public enum NativeSemanticNavigationRequest: Hashable, Sendable {
    /// From a reference to its endnote definition.
    case endnote(number: Int, anchor: NativeSemanticAnchor)
    /// Backlink from an endnote to its n-th reference (1-based ordinal).
    case reference(number: Int, ordinal: Int, anchor: NativeSemanticAnchor)

    public var anchor: NativeSemanticAnchor {
        switch self {
        case .endnote(_, let anchor), .reference(_, _, let anchor): anchor
        }
    }
}

/// NR09C.3 host navigation authority. The renderer owns no scroll view and
/// never moves focus by itself; without a navigator references stay inert.
@MainActor
public protocol NativeDocumentNavigator: AnyObject {
    func reveal(_ request: NativeSemanticNavigationRequest)
}

/// Revision-scoped endnote navigation of one plan: reference runs carry
/// opaque `swiftuimd-note` tokens; endnotes expose their backlinks.
@MainActor
package struct NativeSemanticNotes {
    package static let tokenScheme = "swiftuimd-note"

    package let revision: UUID
    package let targets: [SemanticEndnoteTarget]
    let navigator: (any NativeDocumentNavigator)?
    let tokensByRun: [PreparedNodeID: URL]
    let requestByToken: [URL: NativeSemanticNavigationRequest]
    let backlinksByNote: [PreparedNodeID: [NativeSemanticNavigationRequest]]

    package static func prepare(navigator: (any NativeDocumentNavigator)?,
                               plan: SemanticCompoundCompositionPlan) -> NativeSemanticNotes {
        let targets = plan.endnoteTargets
        guard let navigator else {
            return .init(revision: plan.revision, targets: targets, navigator: nil, tokensByRun: [:],
                         requestByToken: [:], backlinksByNote: [:])
        }
        var tokensByRun: [PreparedNodeID: URL] = [:]
        var requestByToken: [URL: NativeSemanticNavigationRequest] = [:]
        var backlinksByNote: [PreparedNodeID: [NativeSemanticNavigationRequest]] = [:]
        let revision = plan.revision.uuidString
        for target in targets {
            let jump = NativeSemanticNavigationRequest.endnote(number: target.number,
                anchor: NativeSemanticAnchor(blockID: target.definitionBlockID))
            for site in target.references {
                // One opaque token per reference occurrence; no label or text.
                guard let token = URL(string:
                    "\(tokenScheme)://\(revision)/\(target.number)/\(site.ordinal)") else { continue }
                tokensByRun[site.runID] = token
                requestByToken[token] = jump
            }
            backlinksByNote[target.definitionBlockID] = target.references.map {
                .reference(number: target.number, ordinal: $0.ordinal,
                           anchor: NativeSemanticAnchor(blockID: $0.blockID))
            }
        }
        return .init(revision: plan.revision, targets: targets, navigator: navigator,
                     tokensByRun: tokensByRun, requestByToken: requestByToken,
                     backlinksByNote: backlinksByNote)
    }

    /// Token of a reference run, if navigation is bound.
    package func token(forRun id: PreparedNodeID) -> URL? { tokensByRun[id] }

    /// Backlink requests of an endnote definition block, in reference order.
    package func backlinks(forNote definitionBlockID: PreparedNodeID) -> [NativeSemanticNavigationRequest] {
        backlinksByNote[definitionBlockID] ?? []
    }

    /// Own reference tokens reach the navigator; anything else is not handled here.
    package func route(_ url: URL) -> OpenURLAction.Result? {
        guard let request = requestByToken[url], let navigator else { return nil }
        navigator.reveal(request)
        return .handled
    }

    /// Perform one of this revision's own requests; anything else is refused.
    @discardableResult
    package func reveal(_ request: NativeSemanticNavigationRequest) -> Bool {
        guard let navigator, case .reference = request,
              backlinksByNote.values.contains(where: { $0.contains(request) }) else { return false }
        navigator.reveal(request)
        return true
    }
}

private struct NativeSemanticStringsKey: EnvironmentKey {
    static let defaultValue = SemanticAccessibilityStrings.english
}

extension EnvironmentValues {
    /// NR09C.3b: spoken strings of the current presentation, from its locale.
    var nativeSemanticStrings: SemanticAccessibilityStrings {
        get { self[NativeSemanticStringsKey.self] }
        set { self[NativeSemanticStringsKey.self] = newValue }
    }
}

private struct NativeSemanticNotesKey: EnvironmentKey {
    static let defaultValue: NativeSemanticNotes? = nil
}

extension EnvironmentValues {
    var nativeSemanticNotes: NativeSemanticNotes? {
        get { self[NativeSemanticNotesKey.self] }
        set { self[NativeSemanticNotesKey.self] = newValue }
    }
}
