// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// NR09B.7c.1: native document presentation admits only the
/// `markdownV2` role profile. V1 is refused explicitly, never rendered
/// through a legacy fallback.
package enum NativeSemanticProfileRefusal: Error, Equatable, Sendable, CustomStringConvertible {
    case markdownV1

    package var description: String {
        "The native semantic renderer admits only the markdownV2 role profile; markdownV1 is refused."
    }
}

/// One prepared native block at its original semantic occurrence.
/// No new source nodes, parse, provider requests or view-owned style.
package struct NativeSemanticSequenceBlock: Identifiable {
    package enum Content {
        case paragraph(NativeSemanticParagraphPreparation)
        case heading(NativeSemanticVerticalPreparation)
        case table(NativeSemanticTablePreparation)
        case quote(NativeSemanticQuotePlacement)
        case list(NativeSemanticListPlacement)
        case code(NativeSemanticCodeBlockPreparation)
        case rule(NativeSemanticRulePreparation)
        case displayMath(NativeSemanticDisplayMathPreparation)
        case rawHTML(NativeSemanticCodeBlockPreparation)
        case endnote(NativeSemanticEndnotePlacement)
        /// NR09B.7c.2: inert semantic text preview of a deferred leaf.
        case deferred(NativeSemanticDeferredPreparation)
    }

    package let block: BlockDisplayProjection
    package var id: PreparedNodeID { block.id }
    package let rolePath: [SemanticStyleContract.DocumentStyleRole]
    package let content: Content
    /// NR09C.2: typed block semantics from the plan; nil for plain blocks.
    package let accessibility: SemanticBlockAccessibility?
    /// NR09E: effective outer spacing in its sequence (collapsed sibling
    /// gaps and the container's edge rule). The block view applies its own
    /// local spacing; the sequence row applies the difference.
    package fileprivate(set) var placementSpacing = SemanticLocalBlockSpacing(before: 0, after: 0)

    /// The block's own local before/after request, as its view applies it.
    package var ownSpacing: SemanticLocalBlockSpacing {
        switch content {
        case .paragraph(let paragraph): paragraph.vertical.geometry.spacing
        case .heading(let heading): heading.geometry.spacing
        case .table(let table): table.geometry.spacing ?? .init(before: 0, after: 0)
        case .quote(let quote): quote.geometry.spacing
        case .list(let list): list.geometry.spacing
        case .code(let code), .rawHTML(let code): code.spacing
        case .rule(let rule): rule.spacing
        case .displayMath(let math): math.spacing
        case .endnote: .init(before: 0, after: 0)
        case .deferred(let preview): preview.spacing
        }
    }

    var isParagraph: Bool {
        if case .paragraph = content { true } else { false }
    }

    init(block: BlockDisplayProjection, rolePath: [SemanticStyleContract.DocumentStyleRole],
         content: Content, accessibility: SemanticBlockAccessibility?) {
        self.block = block
        self.rolePath = rolePath
        self.content = content
        self.accessibility = accessibility
    }
}

package struct NativeSemanticSequencePlacement {
    package let id: SemanticBlockSequenceID
    package let parent: SemanticBlockSequenceID?
    package let containerBlockID: PreparedNodeID?
    package let breadcrumbs: [SemanticBlockSequenceID]
    package let availableWidth: Double
    package let blocks: [NativeSemanticSequenceBlock]
}

/// Whole-document preparation. Sequence lookup exposes original prepared
/// values, not a new layout request or a focused-reader feature claim.
package struct NativeSemanticDocumentPreparation {
    package let revision: UUID
    package let selection: SemanticStyleSelection
    package let root: SemanticBlockSequenceID
    fileprivate let sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]

    fileprivate init(revision: UUID, selection: SemanticStyleSelection,
        root: SemanticBlockSequenceID,
        sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]) {
        self.revision = revision
        self.selection = selection
        self.root = root
        self.sequences = sequences
    }

    package func sequence(_ id: SemanticBlockSequenceID) -> NativeSemanticSequencePlacement? {
        sequences[id]
    }
}

/// One reflowed semantic subtree, not a synthetic document or a partial
/// whole-document preparation. The original ancestor IDs are navigation
/// context, not prepared sibling or parent views at the new width.
package struct NativeSemanticFocusedPreparation {
    package let revision: UUID
    package let selection: SemanticStyleSelection
    package let documentRoot: SemanticBlockSequenceID
    package let focus: SemanticBlockSequenceID
    fileprivate let sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]

    fileprivate init(revision: UUID, selection: SemanticStyleSelection,
        documentRoot: SemanticBlockSequenceID, focus: SemanticBlockSequenceID,
        sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]) {
        self.revision = revision
        self.selection = selection
        self.documentRoot = documentRoot
        self.focus = focus
        self.sequences = sequences
    }

    package func sequence(_ id: SemanticBlockSequenceID) -> NativeSemanticSequencePlacement? {
        sequences[id]
    }
}

extension NativeSemanticDocumentPreparation {
    /// Actual prepared code and raw HTML source blocks, keyed by block ID.
    var codeCandidates: [PreparedNodeID: NativeSemanticCodeBlockPreparation] {
        nativeSemanticCodeCandidates(sequences)
    }
}

extension NativeSemanticFocusedPreparation {
    var codeCandidates: [PreparedNodeID: NativeSemanticCodeBlockPreparation] {
        nativeSemanticCodeCandidates(sequences)
    }
}

private func nativeSemanticCodeCandidates(
    _ sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement])
    -> [PreparedNodeID: NativeSemanticCodeBlockPreparation] {
    var result: [PreparedNodeID: NativeSemanticCodeBlockPreparation] = [:]
    for sequence in sequences.values {
        for block in sequence.blocks {
            switch block.content {
            case .code(let code), .rawHTML(let code): result[code.blockID] = code
            default: break
            }
        }
    }
    return result
}

/// Native orchestration consumes one immutable semantic plan and already
/// admitted host attachments. Preparation failure is atomic; the caller
/// retains its previous reader. No parsing or provider access in this API.
@MainActor
package enum NativeSemanticSequenceRenderer {
    /// Aggregate budget for this initial explicit host-binding profile,
    /// separate from the existing per-inline assembly and table budgets.
    package static let maximumAttachments = 128

    private struct Request {
        let id: SemanticBlockSequenceID
        let parent: SemanticBlockSequenceID?
        let container: PreparedNodeID?
        let breadcrumbs: [SemanticBlockSequenceID]
        let expectedBlockIDs: [PreparedNodeID]?
        let width: Double
        /// An item of a tight list: its paragraphs have no spacing of their own.
        var tight = false
    }

    private static func validWidth(_ width: Double) -> Bool {
        width.isFinite && width > 0 && width <= SemanticTableTrackLayout.maximumExtent
    }

    package static func prepare(_ plan: SemanticCompoundCompositionPlan,
        availableWidth: Double,
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:],
        links: NativeSemanticLinks? = nil,
        notes: NativeSemanticNotes? = nil,
        block: PreparedNodeID? = nil,
        blockAccessibility: [PreparedNodeID: SemanticBlockAccessibility]? = nil) throws
        -> NativeSemanticDocumentPreparation? {
        guard let sequences = try prepareSubtree(plan, startingAt: plan.root,
            availableWidth: availableWidth, attachments: attachments, links: links,
            notes: notes, rootBlock: block, blockAccessibility: blockAccessibility) else { return nil }
        return .init(revision: plan.revision, selection: plan.selection,
            root: plan.root, sequences: sequences)
    }

    /// The only native preparation engine, used for both whole-document
    /// and expanded focus. The semantic plan is immutable and already
    /// contains the original hierarchy; only the selected subtree enters
    /// the width-sensitive worklist.
    private static func prepareSubtree(_ plan: SemanticCompoundCompositionPlan,
        startingAt sequenceID: SemanticBlockSequenceID, availableWidth: Double,
        attachments: [PreparedNodeID: NativeInlineAttachment],
        links: NativeSemanticLinks?, notes: NativeSemanticNotes?,
        rootBlock: PreparedNodeID? = nil,
        blockAccessibility shared: [PreparedNodeID: SemanticBlockAccessibility]? = nil) throws
        -> [SemanticBlockSequenceID: NativeSemanticSequencePlacement]? {
        // NR09B.7c.1: explicit admission boundary before any measurement.
        guard plan.selection.snapshot.theme.profile == .markdownV2 else {
            throw NativeSemanticProfileRefusal.markdownV1
        }
        guard validWidth(availableWidth), plan.context.revision == plan.revision,
              plan.root == .document(plan.revision),
              let start = plan.sequence(sequenceID), start.id == sequenceID,
              start.breadcrumbs.first == plan.root,
              start.breadcrumbs.last == sequenceID else { return nil }

        // Verify the starting edge from the original semantic plan. This
        // reads parent identity/child metadata only: it never measures or
        // prepares ancestors or siblings, including unsupported compounds.
        let expectedBlockIDs: [PreparedNodeID]?
        var tight = false
        if sequenceID == plan.root {
            guard start.parent == nil, start.containerBlockID == nil,
                  start.breadcrumbs == [plan.root] else { return nil }
            expectedBlockIDs = nil
        } else {
            guard let parentID = start.parent,
                  let containerID = start.containerBlockID,
                  containerID.revision == plan.revision,
                  let parent = plan.sequence(parentID),
                  parent.breadcrumbs + [sequenceID] == start.breadcrumbs,
                  let owner = parent.blocks.first(where: { $0.id == containerID })
            else { return nil }
            switch owner.content {
            case .quote(let geometry, let childID):
                guard geometry.blockID == containerID, childID == sequenceID,
                      sequenceID == .quote(containerID) else { return nil }
                expectedBlockIDs = geometry.childIDs
            case .list(let geometry, let itemSequences):
                guard geometry.blockID == containerID,
                      let index = itemSequences.firstIndex(of: sequenceID),
                      geometry.items.indices.contains(index),
                      sequenceID == .listItem(geometry.items[index].id)
                else { return nil }
                expectedBlockIDs = geometry.items[index].childIDs
                tight = geometry.tight
            case .leaf, .endnote:
                // In particular, endnote bodies cannot acquire a new
                // entry point through native focus.
                return nil
            }
        }

        guard attachments.count <= maximumAttachments else {
            throw InlineAttachmentBindingError.tooManyOccurrences
        }
        // Check the original revision/context before measuring any content.
        // A path is an occurrence address, never an artwork fingerprint.
        for id in attachments.keys.sorted(by: {
            if $0.revision != $1.revision { return $0.revision.uuidString < $1.revision.uuidString }
            return $0.path.lexicographicallyPrecedes($1.path)
        }) {
            guard id.revision == plan.revision, plan.context.rolePath(for: id) != nil else {
                throw InlineAttachmentBindingError.unknownOccurrence(id)
            }
        }

        // NR09C.1: grants of another revision are refused, never rebound.
        if let links, links.revision != plan.revision {
            throw NativeSemanticLinkError.foreignRevision
        }
        if let notes, notes.revision != plan.revision {
            throw NativeSemanticLinkError.foreignRevision
        }
        // 0.2.0 (P0-4): block views pass the map the revision store holds.
        let blockAccessibility = shared ?? plan.blockAccessibility
        var inlineStyle = NativeInlineStyle()
        inlineStyle.linkTokens = links?.tokensByRun ?? [:]
        inlineStyle.noteTokens = notes?.tokensByRun ?? [:]

        var consumed = Set<PreparedNodeID>()
        func localBindings(_ text: InlineTextProjection) throws
            -> [PreparedNodeID: NativeInlineAttachment] {
            var local: [PreparedNodeID: NativeInlineAttachment] = [:]
            for run in text.runs {
                guard let attachment = attachments[run.id] else { continue }
                guard (run.role == .imageFallback && run.image != nil) ||
                      (run.role == .mathInline && run.formula != nil) else {
                    throw InlineAttachmentBindingError.unsupportedRole(run.id)
                }
                guard consumed.insert(run.id).inserted else {
                    throw InlineAttachmentBindingError.duplicateOccurrence(run.id)
                }
                local[run.id] = attachment
            }
            return local
        }

        var pending = [Request(id: sequenceID, parent: start.parent,
            container: start.containerBlockID, breadcrumbs: start.breadcrumbs,
            expectedBlockIDs: expectedBlockIDs, width: availableWidth, tight: tight)]
        var sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement] = [:]
        var seenBlocks = Set<PreparedNodeID>()
        while let request = pending.popLast() {
            guard validWidth(request.width), sequences[request.id] == nil,
                  let sequence = plan.sequence(request.id),
                  sequence.id == request.id, sequence.parent == request.parent,
                  sequence.containerBlockID == request.container,
                  sequence.breadcrumbs == request.breadcrumbs else { return nil }
            if let expected = request.expectedBlockIDs, sequence.blocks.map(\.id) != expected {
                return nil
            }

            var blocks: [NativeSemanticSequenceBlock] = []
            blocks.reserveCapacity(sequence.blocks.count)
            var children: [Request] = []
            // NR10.5 R2c: a block view admits exactly one top-level block of
            // the root sequence; the plan keeps the whole document context.
            var entries = sequence.blocks[...]
            if let rootBlock, sequence.id == plan.root {
                guard sequenceID == plan.root, rootBlock.revision == plan.revision,
                      let index = sequence.blocks.firstIndex(where: { $0.id == rootBlock })
                else { return nil }
                entries = sequence.blocks[index...index]
            }
            // The comments that mark pages say nothing to a reader. A view
            // of one block still shows them, so an editor can reach them.
            let hidesPageMarks = sequence.id == plan.root && rootBlock == nil
            for entry in entries where !(hidesPageMarks && plan.context.isPageMark(entry.id)) {
                guard entry.id.revision == plan.revision,
                      seenBlocks.insert(entry.id).inserted,
                      plan.context.rolePath(for: entry.id) == entry.rolePath else { return nil }

                let content: NativeSemanticSequenceBlock.Content
                switch (entry.content, entry.block.content) {
                case (.quote(let geometry, let childID), .quote(let raw)):
                    guard geometry.blockID == entry.id, geometry.childIDs == raw.map(\.id),
                          let placed = NativeSemanticCompoundPlacementRenderer.prepareQuote(
                            geometry, sequence: childID, availableWidth: request.width) else { return nil }
                    content = .quote(placed)
                    children.append(.init(id: childID, parent: sequence.id, container: entry.id,
                        breadcrumbs: sequence.breadcrumbs + [childID],
                        expectedBlockIDs: geometry.childIDs, width: placed.childWidth))

                case (.list(let geometry, let itemSequences), .list(let raw)):
                    guard geometry.blockID == entry.id, geometry.tight == raw.tight,
                          geometry.items.map(\.id) == raw.items.map(\.id),
                          geometry.items.map(\.childIDs) == raw.items.map({ $0.blocks.map(\.id) }),
                          itemSequences == raw.items.map({ SemanticBlockSequenceID.listItem($0.id) }),
                          let placed = NativeSemanticCompoundPlacementRenderer.prepareList(
                            geometry, itemSequences: itemSequences, availableWidth: request.width,
                            markerTopInset: NativeSemanticVerticalRenderer.lineBox(selection: plan.selection,
                                rolePath: entry.rolePath + [.listItem, .paragraph])?.halfLeadingPoints ?? 0)
                    else { return nil }
                    content = .list(placed)
                    for item in placed.items {
                        children.append(.init(id: item.sequence, parent: sequence.id, container: entry.id,
                            breadcrumbs: sequence.breadcrumbs + [item.sequence],
                            expectedBlockIDs: item.geometry.childIDs, width: placed.childWidth,
                            tight: geometry.tight))
                    }

                case (.leaf, .paragraph(let text)):
                    let local = try localBindings(text)
                    guard let paragraph = try NativeSemanticParagraphRenderer.prepare(entry.block,
                        context: plan.context, selection: plan.selection, style: inlineStyle,
                        attachments: local, layoutDirection: .leftToRight),
                        paragraph.vertical.blockID == entry.id else { return nil }
                    content = .paragraph(paragraph)

                case (.leaf, .heading(let level, let text)):
                    let local = try localBindings(text)
                    guard let heading = try NativeSemanticVerticalRenderer.prepare(entry.block,
                        context: plan.context, selection: plan.selection,
                        style: inlineStyle, attachments: local),
                        heading.blockID == entry.id else { return nil }
                    content = .heading(heading)

                case (.leaf, .table(let table)):
                    var local: [PreparedNodeID: NativeInlineAttachment] = [:]
                    for row in table.rows {
                        for cell in row.cells {
                            let cellBindings = try localBindings(cell.content)
                            for (id, binding) in cellBindings { local[id] = binding }
                        }
                    }
                    guard let measured = try NativeSemanticTableRenderer.prepare(entry.block,
                        context: plan.context, selection: plan.selection, availableWidth: request.width,
                        style: inlineStyle, attachments: local),
                        measured.geometry.blockID == entry.id else { return nil }
                    content = .table(measured)

                case (.leaf, .code), (.leaf, .mathDisplay), (.leaf, .thematicBreak):
                    switch entry.block.content {
                    case .code:
                        guard let code = NativeSemanticLeafRenderer.prepareCode(entry.block,
                            context: plan.context, selection: plan.selection),
                            code.blockID == entry.id, code.rolePath == entry.rolePath else { return nil }
                        content = .code(code)
                    case .thematicBreak:
                        guard let rule = NativeSemanticLeafRenderer.prepareRule(entry.block,
                            context: plan.context, selection: plan.selection),
                            rule.blockID == entry.id else { return nil }
                        content = .rule(rule)
                    default:
                        guard let math = NativeSemanticLeafRenderer.prepareDisplayMath(entry.block,
                            context: plan.context, selection: plan.selection),
                            math.blockID == entry.id, math.rolePath == entry.rolePath else { return nil }
                        content = .displayMath(math)
                    }

                case (.endnote(let number, let childID), .deferred(let preview)):
                    guard preview.kind == .footnote, childID == .footnote(entry.id),
                          let note = plan.context.endnotes?.note(number: number), note.id == entry.id,
                          let placed = NativeSemanticEndnoteRenderer.prepare(entry.block, number: number,
                            sequence: childID, rolePath: entry.rolePath, selection: plan.selection,
                            availableWidth: request.width) else { return nil }
                    content = .endnote(notes?.backlinks(forNote: entry.id).isEmpty == false
                        ? placed.navigationBound() : placed)
                    children.append(.init(id: childID, parent: sequence.id, container: entry.id,
                        breadcrumbs: sequence.breadcrumbs + [childID],
                        expectedBlockIDs: note.blocks.map(\.id), width: placed.childWidth))

                case (.leaf, .deferred(let preview)) where preview.kind == .rawHTML &&
                    plan.context.rawHTMLSource(for: entry.id) != nil:
                    guard let html = NativeSemanticLeafRenderer.prepareRawHTML(entry.block,
                        context: plan.context, selection: plan.selection),
                        html.blockID == entry.id, html.rolePath == entry.rolePath else { return nil }
                    content = .rawHTML(html)

                case (.leaf, .deferred):
                    // Custom blocks, refused notes and refused raw HTML keep
                    // an explicit, visible inert text preview (NR09B.7c.2).
                    guard let preview = NativeSemanticLeafRenderer.prepareDeferred(entry.block,
                        context: plan.context, selection: plan.selection),
                        preview.blockID == entry.id else { return nil }
                    content = .deferred(preview)

                default:
                    // The admitted compound plan may not change block kind
                    // or represent a compound as an opaque leaf.
                    return nil
                }
                blocks.append(.init(block: entry.block, rolePath: entry.rolePath, content: content,
                    accessibility: blockAccessibility[entry.id]))
            }
            // NR09E: collapsed sibling spacing and the container's edge rule.
            let placements = SemanticSequenceSpacing.placements(
                blocks.map {
                    // CommonMark writes no paragraph in a tight item, so a list
                    // nested in it follows the text without a gap.
                    .init(spacing: request.tight && $0.isParagraph ? .init(before: 0, after: 0) : $0.ownSpacing,
                        isParagraph: $0.isParagraph)
                },
                edges: .edges(for: sequence.id))
            for index in blocks.indices { blocks[index].placementSpacing = placements[index] }
            sequences[sequence.id] = .init(id: sequence.id, parent: sequence.parent,
                containerBlockID: sequence.containerBlockID, breadcrumbs: sequence.breadcrumbs,
                availableWidth: request.width, blocks: blocks)
            // Preserve actual child order when consuming the worklist.
            // Every sequence and block is admitted at most once.
            pending.append(contentsOf: children.reversed())
        }

        if let unconsumed = attachments.keys.filter({ !consumed.contains($0) }).min(by: {
            $0.path.lexicographicallyPrecedes($1.path)
        }) {
            throw InlineAttachmentBindingError.unknownOccurrence(unconsumed)
        }
        return sequences
    }

    /// Prepare exactly the admitted focus subtree at a host-supplied width.
    /// Attachments must be current, explicitly admitted for actual inline
    /// occurrences in this subtree; no implicit reuse of old art or layout.
    package static func prepareFocused(_ plan: SemanticCompoundCompositionPlan,
        focusing sequenceID: SemanticBlockSequenceID, availableWidth: Double,
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:],
        links: NativeSemanticLinks? = nil,
        notes: NativeSemanticNotes? = nil) throws
        -> NativeSemanticFocusedPreparation? {
        guard let sequences = try prepareSubtree(plan, startingAt: sequenceID,
            availableWidth: availableWidth, attachments: attachments, links: links,
            notes: notes) else { return nil }
        return .init(revision: plan.revision, selection: plan.selection,
            documentRoot: plan.root, focus: sequenceID, sequences: sequences)
    }
}

@MainActor
package struct NativeSemanticFocusedSequenceView: View {
    package let preparation: NativeSemanticFocusedPreparation
    private let codeHighlights: NativeSemanticCodeHighlights?
    private let blockArtwork: NativeSemanticBlockArtwork?
    private let images: NativeSemanticImages?
    private let links: NativeSemanticLinks?
    private let notes: NativeSemanticNotes?

    /// Bindings of another revision are not bound.
    package init(preparation: NativeSemanticFocusedPreparation,
        codeHighlights: NativeSemanticCodeHighlights? = nil,
        richArtwork: NativeSemanticRichArtwork? = nil,
        images: NativeSemanticImages? = nil,
        links: NativeSemanticLinks? = nil,
        notes: NativeSemanticNotes? = nil) {
        self.preparation = preparation
        self.links = links?.revision == preparation.revision ? links : nil
        self.notes = notes?.revision == preparation.revision ? notes : nil
        self.codeHighlights = codeHighlights?.revision == preparation.revision ? codeHighlights : nil
        self.blockArtwork = richArtwork?.revision == preparation.revision ? richArtwork?.blocks : nil
        self.images = images?.revision == preparation.revision ? images : nil
    }

    package var body: some View {
        NativeSemanticSequencePresentation(sequences: preparation.sequences,
            id: preparation.focus, codeHighlights: codeHighlights, blockArtwork: blockArtwork,
            images: images, links: links, notes: notes)
    }
}

@MainActor
package struct NativeSemanticSequenceView: View {
    package let preparation: NativeSemanticDocumentPreparation
    /// The selected original sequence, at its already prepared width.
    package let sequenceID: SemanticBlockSequenceID
    private let codeHighlights: NativeSemanticCodeHighlights?
    private let blockArtwork: NativeSemanticBlockArtwork?
    private let images: NativeSemanticImages?
    private let links: NativeSemanticLinks?
    private let notes: NativeSemanticNotes?

    /// Lazy creates only the root block views SwiftUI currently needs;
    /// nested containers keep their eager composition (NR09B.7c.3).
    package let layout: MarkdownLayoutMode

    /// Bindings of another revision are not bound.
    package init(preparation: NativeSemanticDocumentPreparation,
        codeHighlights: NativeSemanticCodeHighlights? = nil,
        richArtwork: NativeSemanticRichArtwork? = nil,
        images: NativeSemanticImages? = nil,
        layout: MarkdownLayoutMode = .eager,
        links: NativeSemanticLinks? = nil,
        notes: NativeSemanticNotes? = nil) {
        self.preparation = preparation
        self.links = links?.revision == preparation.revision ? links : nil
        self.notes = notes?.revision == preparation.revision ? notes : nil
        self.sequenceID = preparation.root
        self.layout = layout
        self.codeHighlights = codeHighlights?.revision == preparation.revision ? codeHighlights : nil
        self.blockArtwork = richArtwork?.revision == preparation.revision ? richArtwork?.blocks : nil
        self.images = images?.revision == preparation.revision ? images : nil
    }

    /// Read-only structural focus on a sequence admitted by this exact
    /// preparation. No new layout, parse, provider requests or edit grant.
    package init?(preparation: NativeSemanticDocumentPreparation,
        focusing sequenceID: SemanticBlockSequenceID,
        codeHighlights: NativeSemanticCodeHighlights? = nil,
        richArtwork: NativeSemanticRichArtwork? = nil,
        images: NativeSemanticImages? = nil,
        links: NativeSemanticLinks? = nil,
        notes: NativeSemanticNotes? = nil) {
        // Membership in the immutable preparation is the authority.
        // Foreign revisions and unadmitted/deferred sequences have no entry.
        if case .footnote = sequenceID { return nil }
        guard preparation.sequence(sequenceID) != nil else { return nil }
        self.preparation = preparation
        self.sequenceID = sequenceID
        self.layout = .eager
        self.links = links?.revision == preparation.revision ? links : nil
        self.notes = notes?.revision == preparation.revision ? notes : nil
        self.codeHighlights = codeHighlights?.revision == preparation.revision ? codeHighlights : nil
        self.blockArtwork = richArtwork?.revision == preparation.revision ? richArtwork?.blocks : nil
        self.images = images?.revision == preparation.revision ? images : nil
    }

    package var body: some View {
        NativeSemanticSequencePresentation(sequences: preparation.sequences, id: sequenceID,
            codeHighlights: codeHighlights, blockArtwork: blockArtwork, images: images,
            links: links, notes: notes, lazy: layout == .lazy)
    }
}

/// One presentation boundary for whole-document, same-width focus and
/// expanded focus. All consume an immutable, copy-on-write sequence map.
@MainActor
private struct NativeSemanticSequencePresentation: View {
    let sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]
    let id: SemanticBlockSequenceID
    let codeHighlights: NativeSemanticCodeHighlights?
    let blockArtwork: NativeSemanticBlockArtwork?
    let images: NativeSemanticImages?
    let links: NativeSemanticLinks?
    let notes: NativeSemanticNotes?
    var lazy = false
    @Environment(\.locale) private var locale

    var body: some View {
        NativeSemanticSequenceContent(sequences: sequences, id: id, lazy: lazy)
            .modifier(NativeLazyTextSelection(lazy: lazy))
            .nativeSemanticLinkRouting(links, notes: notes)
            .environment(\.nativeSemanticStrings,
                SemanticAccessibilityStrings(localeIdentifier: locale.identifier))
            .environment(\.nativeSemanticCodeHighlights, codeHighlights)
            .environment(\.nativeSemanticBlockArtwork, blockArtwork)
            .environment(\.nativeSemanticImages, images)
            // The immutable preparation is the sole binding authority; a
            // host catalog in the environment cannot rebind it.
            .nativeImageResources(nil)
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.disabled)
    }
}

/// Root and nested containers use exactly the same composition. The
/// immutable sequence map is shared by value; no view stores child views.
@MainActor
private struct NativeSemanticSequenceContent: View {
    let sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]
    let id: SemanticBlockSequenceID
    /// Only the presentation root may be lazy; nested content stays eager.
    var lazy = false
    @Environment(\.nativeSemanticStrings) private var strings

    var body: some View {
        if let sequence = sequences[id] {
            Group {
                if lazy {
                    LazyVStack(alignment: .leading, spacing: 0) { rows(sequence) }
                } else {
                    VStack(alignment: .leading, spacing: 0) { rows(sequence) }
                }
            }
            .frame(width: CGFloat(sequence.availableWidth), alignment: .leading)
        } else {
            // Defensive visible invariant failure, unreachable for an
            // admitted preparation. Never silently omit a missing child.
            Text(verbatim: strings.sequenceUnavailable)
                .foregroundStyle(.secondary)
        }
    }

    private func rows(_ sequence: NativeSemanticSequencePlacement) -> some View {
        ForEach(sequence.blocks) { block in
            NativeSemanticSequenceBlockContent(sequences: sequences, block: block)
                // NR09E: the view applied its own local spacing; adjust to
                // the prepared placement (may be negative, never in body math).
                .padding(.top, CGFloat(block.placementSpacing.before - block.ownSpacing.before))
                .padding(.bottom, CGFloat(block.placementSpacing.after - block.ownSpacing.after))
                .modifier(NativeSemanticBlockAccessibilityModifier(value: block.accessibility))
                .id(NativeSemanticAnchor(blockID: block.id))
                .frame(width: CGFloat(sequence.availableWidth), alignment: .leading)
        }
    }
}

@MainActor
private struct NativeSemanticSequenceBlockContent: View {
    let sequences: [SemanticBlockSequenceID: NativeSemanticSequencePlacement]
    let block: NativeSemanticSequenceBlock
    @Environment(\.nativeSemanticImages) private var images

    @ViewBuilder var body: some View {
        switch block.content {
        case .paragraph(let paragraph):
            if let image = images?.standaloneImage(for: block.id) {
                // NR09B.7b.3: responsive standalone block at the paragraph's
                // admitted local spacing; the label stays accessible.
                NativeRasterImageView(image: image.image, label: image.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, CGFloat(paragraph.vertical.geometry.spacing.before))
                    .padding(.bottom, CGFloat(paragraph.vertical.geometry.spacing.after))
            } else {
                NativeSemanticParagraphView(preparation: paragraph)
            }
        case .heading(let heading):
            NativeSemanticVerticalBlockView(preparation: heading)
        case .table(let table):
            NativeSemanticTableView(preparation: table)
        case .quote(let quote):
            NativeSemanticQuotePlacementView(preparation: quote) { id in
                NativeSemanticSequenceContent(sequences: sequences, id: id)
            }
        case .list(let list):
            NativeSemanticListPlacementView(preparation: list) { id in
                NativeSemanticSequenceContent(sequences: sequences, id: id)
            }
        case .code(let code):
            NativeSemanticCodeBlockView(preparation: code)
        case .rule(let rule):
            NativeSemanticRuleView(preparation: rule)
        case .displayMath(let math):
            NativeSemanticDisplayMathView(preparation: math)
        case .rawHTML(let html):
            NativeSemanticCodeBlockView(preparation: html)
        case .endnote(let note):
            NativeSemanticEndnoteView(preparation: note) { id in
                NativeSemanticSequenceContent(sequences: sequences, id: id)
            }
        case .deferred(let preview):
            NativeSemanticDeferredView(preparation: preview)
        }
    }
}

/// NR09C.2: applies the prepared block semantics; no derivation in body.
private struct NativeSemanticBlockAccessibilityModifier: ViewModifier {
    let value: SemanticBlockAccessibility?
    @Environment(\.nativeSemanticStrings) private var strings

    func body(content: Content) -> some View {
        switch value {
        case .heading(let level)?:
            content
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(nativeHeadingLevel(level))
        case .list?, .table?:
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(verbatim: value.flatMap(strings.describe) ?? ""))
        case .displayFormula?:
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: value.flatMap(strings.describe) ?? ""))
        case nil:
            content
        }
    }
}

private func nativeHeadingLevel(_ level: Int) -> AccessibilityHeadingLevel {
    switch level {
    case 1: .h1
    case 2: .h2
    case 3: .h3
    case 4: .h4
    case 5: .h5
    case 6: .h6
    default: .unspecified
    }
}
