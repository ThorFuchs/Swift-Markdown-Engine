// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// Bind only completed artifacts to exact source occurrences. Producer failure
/// stays visible as the original code plus a short diagnostic.
package enum NativeRichResolution: Sendable {
    case ready(NativeRichPDF)
    case failed(RichArtifactSource, String)

    package var source: RichArtifactSource {
        switch self {
        case .ready(let art): art.request.content
        case .failed(let source, _): source
        }
    }
}

/// Sendable block-artwork selection carried to leaf views of one revision.
struct NativeSemanticBlockArtwork: Sendable {
    let revision: UUID
    let values: [PreparedNodeID: NativeRichResolution]

    /// Exact occurrence and exact typed source; anything else stays literal.
    func resolution(for id: PreparedNodeID, source: RichArtifactSource) -> NativeRichResolution? {
        guard id.revision == revision, let value = values[id], value.source == source else { return nil }
        return value
    }
}

/// NR09B.7b.2: host-completed rich artwork bound to the actual occurrences
/// of one semantic plan (`SemanticCompoundCompositionPlan.richOccurrences`).
/// Display formulas and named math/mermaid fences select artwork or a
/// visible failure at presentation. Inline formulas become measured
/// attachments for the next semantic preparation, so text layout reserves
/// their geometry. No provider is started here; unbound occurrences keep
/// their readable source.
package struct NativeSemanticRichArtwork {
    /// The established request budget of the rich document session.
    package static let maximumOccurrences = 32
    package static let maximumArtworkBytes = 32 * 1024 * 1024

    package let revision: UUID
    let blocks: NativeSemanticBlockArtwork
    /// Pass to `NativeSemanticSequenceRenderer.prepare(_:availableWidth:attachments:)`.
    package let inlineAttachments: [PreparedNodeID: NativeInlineAttachment]

    package var blockIDs: Set<PreparedNodeID> { Set(blocks.values.keys) }

    /// 0.2.0 (P0-4): `occurrences` and `spoken` may come from the shared
    /// revision store; nil computes them from the plan here.
    @MainActor
    package static func prepare(_ resolutions: [PreparedNodeID: NativeRichResolution],
        plan: SemanticCompoundCompositionPlan,
        strings: SemanticAccessibilityStrings = .english,
        within block: PreparedNodeID? = nil,
        occurrences scoped: [SemanticRichOccurrence]? = nil,
        spoken shared: [PreparedNodeID: SemanticInlineAccessibility]? = nil) -> Self {
        var blocks: [PreparedNodeID: NativeRichResolution] = [:]
        var inline: [PreparedNodeID: NativeInlineAttachment] = [:]
        var bytes = 0
        let spoken = shared ?? plan.inlineAccessibility
        // NR10.5 R2c: a block view's budget covers its own occurrences only.
        let occurrences = scoped ?? block.map { block in
            plan.richOccurrences.filter { $0.id.path.starts(with: block.path) }
        } ?? plan.richOccurrences
        for occurrence in occurrences.prefix(maximumOccurrences) {
            guard occurrence.id.revision == plan.revision,
                  let resolution = resolutions[occurrence.id],
                  resolution.source == occurrence.source else { continue }
            switch (occurrence.placement, resolution) {
            case (.block, .ready(let art)):
                guard art.pdf.count <= maximumArtworkBytes - bytes else { continue }
                bytes += art.pdf.count
                blocks[occurrence.id] = resolution
            case (.block, .failed):
                blocks[occurrence.id] = resolution
            case (.inline, .ready(let art)):
                guard art.pdf.count <= maximumArtworkBytes - bytes,
                      let attachment = try? art.inlineAttachment(
                          label: spoken[occurrence.id].map(strings.describe) ?? occurrence.fallback) else { continue }
                bytes += art.pdf.count
                inline[occurrence.id] = attachment
            case (.inline, .failed):
                // The delimited fallback text stays in the layout.
                continue
            }
        }
        return .init(revision: plan.revision, blocks: .init(revision: plan.revision, values: blocks),
            inlineAttachments: inline)
    }
}

private struct NativeSemanticBlockArtworkKey: EnvironmentKey {
    static let defaultValue: NativeSemanticBlockArtwork? = nil
}

extension EnvironmentValues {
    var nativeSemanticBlockArtwork: NativeSemanticBlockArtwork? {
        get { self[NativeSemanticBlockArtworkKey.self] }
        set { self[NativeSemanticBlockArtworkKey.self] = newValue }
    }
}
