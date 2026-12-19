// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// NR09B.7b.3: host-admitted still images bound to the actual image runs of
/// one semantic plan (`SemanticCompoundCompositionPlan.imageOccurrences`).
/// The catalog must belong to the exact prepared source. A sole unlinked
/// paragraph image becomes a responsive standalone block; every other image
/// becomes a measured inline reservation for the next semantic preparation.
/// No URL/path inference, I/O or decoding happens here.
@MainActor
package final class NativeSemanticImages {
    /// The established image attempt budget of the legacy presentation.
    package static let maximumOccurrences = 32

    package let revision: UUID
    /// Pass to `NativeSemanticSequenceRenderer.prepare(_:availableWidth:attachments:)`,
    /// merged with formula attachments (occurrence IDs are disjoint).
    package let inlineAttachments: [PreparedNodeID: NativeInlineAttachment]
    private let standalone: [PreparedNodeID: NativeStandaloneImage]

    package var standaloneBlockIDs: Set<PreparedNodeID> { Set(standalone.keys) }

    private init(revision: UUID, inlineAttachments: [PreparedNodeID: NativeInlineAttachment],
        standalone: [PreparedNodeID: NativeStandaloneImage]) {
        self.revision = revision
        self.inlineAttachments = inlineAttachments
        self.standalone = standalone
    }

    /// 0.2.0 (P0-4): `occurrences`, `spoken` and `sourceMatches` let a
    /// block view pass its own occurrences (its own budget) and values the
    /// shared revision store computed once; nil computes them here.
    package static func prepare(resources: NativeImageResources, display: PreparedDisplayDocument,
        plan: SemanticCompoundCompositionPlan,
        strings: SemanticAccessibilityStrings = .english,
        occurrences: [SemanticImageOccurrence]? = nil,
        spoken: [PreparedNodeID: SemanticInlineAccessibility]? = nil,
        sourceMatches: Bool? = nil) -> NativeSemanticImages {
        guard plan.revision == display.revision,
              sourceMatches ?? resources.matches(source: display.document.source) else {
            return .init(revision: plan.revision, inlineAttachments: [:], standalone: [:])
        }
        var inline: [PreparedNodeID: NativeInlineAttachment] = [:]
        var standalone: [PreparedNodeID: NativeStandaloneImage] = [:]
        let spoken = spoken ?? plan.inlineAccessibility
        for occurrence in (occurrences ?? plan.imageOccurrences).prefix(maximumOccurrences) {
            guard occurrence.id.revision == plan.revision,
                  let image = resources.image(for: occurrence.reference) else { continue }
            let label = occurrence.reference.accessibilityLabel
            if occurrence.standalone {
                standalone[occurrence.blockID] = .init(image: image, label: label)
            } else if let attachment = image.attachment(
                label: spoken[occurrence.id].map(strings.describe) ?? label) {
                inline[occurrence.id] = attachment
            }
        }
        return .init(revision: plan.revision, inlineAttachments: inline, standalone: standalone)
    }

    /// Exact paragraph block of this revision; anything else stays text.
    func standaloneImage(for blockID: PreparedNodeID) -> NativeStandaloneImage? {
        guard blockID.revision == revision else { return nil }
        return standalone[blockID]
    }
}

private struct NativeSemanticImagesKey: EnvironmentKey {
    static let defaultValue: NativeSemanticImages? = nil
}

extension EnvironmentValues {
    var nativeSemanticImages: NativeSemanticImages? {
        get { self[NativeSemanticImagesKey.self] }
        set { self[NativeSemanticImagesKey.self] = newValue }
    }
}

package struct NativeStandaloneImage {
    package let image: NativeRasterImage
    package let label: String
}

private struct NativeImageResourcesKey: EnvironmentKey {
    static let defaultValue: NativeImageResources? = nil
}

extension EnvironmentValues {
    var nativeImageResources: NativeImageResources? {
        get { self[NativeImageResourcesKey.self] }
        set { self[NativeImageResourcesKey.self] = newValue }
    }
}

extension View {
    /// Opt in to a host-owned catalog for one exact source. Omitting it
    /// preserves literal image labels; no default resource authority.
    public func nativeImageResources(_ resources: NativeImageResources?) -> some View {
        environment(\.nativeImageResources, resources)
    }
}
