// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation
import SwiftUI
import SwiftUIMDCore

/// Read-only, revision-local navigation. These are not source edit grants,
/// external links, fabricated headings or persistent cross-revision anchors.
package enum NativeSemanticNavigationAction: Equatable, Sendable {
    case enter(SemanticBlockSequenceID)
    case ancestor(SemanticBlockSequenceID)
    case back
}

package struct NativeSemanticNavigationDestination: Identifiable, Equatable, Sendable {
    package let id: SemanticBlockSequenceID
    package let containerBlockID: PreparedNodeID?
    package let title: String
}

/// Atomic visible state: the rendered focus, the original breadcrumbs and
/// the actual immediate child destinations always belong to one input and
/// one navigation generation. Tokens reject late actions, including ABA.
package struct NativeSemanticNavigationSnapshot {
    package let token: UUID
    package let preparation: NativeSemanticFocusedPreparation
    package let breadcrumbs: [NativeSemanticNavigationDestination]
    package let destinations: [NativeSemanticNavigationDestination]
    package var canGoBack: Bool { breadcrumbs.count > 1 }
}

/// The host owns the lifetime of this read-only session. A session binds
/// one immutable plan, explicit width/style and admitted current art map.
/// Construct a new session when any input changes; never reuse old art.
@Observable @MainActor
package final class NativeSemanticReaderNavigation {
    package private(set) var snapshot: NativeSemanticNavigationSnapshot

    private let plan: SemanticCompoundCompositionPlan
    private let availableWidth: Double
    // The full map was admitted by root preparation before the session
    // became visible. It is never supplemented from a prior snapshot.
    private let attachments: [PreparedNodeID: NativeInlineAttachment]
    /// NR09C.3b: language of the generated destination titles.
    package let strings: SemanticAccessibilityStrings

    package init?(_ plan: SemanticCompoundCompositionPlan, availableWidth: Double,
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:],
        strings: SemanticAccessibilityStrings = .english) throws {
        guard let prepared = try NativeSemanticSequenceRenderer.prepareFocused(
            plan, focusing: plan.root, availableWidth: availableWidth,
            attachments: attachments),
            let initial = Self.makeSnapshot(plan: plan, preparation: prepared, strings: strings)
        else { return nil }
        self.strings = strings
        self.plan = plan
        self.availableWidth = availableWidth
        self.attachments = attachments
        self.snapshot = initial
    }

    /// The same action boundary is used by native Buttons and direct hosts.
    /// Invalid or stale actions refuse; an unsuccessful preparation never
    /// replaces the current visible snapshot.
    @discardableResult
    package func perform(_ action: NativeSemanticNavigationAction,
        from token: UUID) throws -> Bool {
        // The generation token, not just the current sequence ID, is
        // required: returning to a location does not revive old actions.
        let current = snapshot
        guard token == current.token else { return false }
        let target: SemanticBlockSequenceID
        switch action {
        case .enter(let id):
            guard current.destinations.contains(where: { $0.id == id })
            else { return false }
            target = id
        case .ancestor(let id):
            guard current.breadcrumbs.dropLast().contains(where: { $0.id == id })
            else { return false }
            target = id
        case .back:
            guard let parent = current.preparation.sequence(current.preparation.focus)?.parent,
                  current.breadcrumbs.dropLast().last?.id == parent else { return false }
            target = parent
        }

        // All computations are local. A refused or thrown preparation
        // must not replace the visible focus, breadcrumbs or generation.
        guard let scoped = Self.scopedBindings(attachments, in: plan, focusing: target),
              let prepared = try NativeSemanticSequenceRenderer.prepareFocused(
                plan, focusing: target, availableWidth: availableWidth,
                attachments: scoped),
              let next = Self.makeSnapshot(plan: plan, preparation: prepared, strings: strings)
        else { return false }
        snapshot = next
        return true
    }

    /// Navigation descriptors come from the original semantic edges, not
    /// view order, displayed text or reconstructed numeric occurrence IDs.
    private static func directDestinations(in plan: SemanticCompoundCompositionPlan,
        sequenceID: SemanticBlockSequenceID,
        strings: SemanticAccessibilityStrings) -> [NativeSemanticNavigationDestination]? {
        guard let sequence = plan.sequence(sequenceID) else { return nil }
        let quoteCount = sequence.blocks.reduce(0) { count, block in
            if case .quote = block.content { return count + 1 }
            return count
        }
        var quoteOrdinal = 0
        var seen = Set<SemanticBlockSequenceID>()
        var result: [NativeSemanticNavigationDestination] = []

        func append(_ id: SemanticBlockSequenceID, owner: PreparedNodeID, title: String) -> Bool {
            guard seen.insert(id).inserted, owner.revision == plan.revision,
                  let child = plan.sequence(id), child.id == id,
                  child.parent == sequence.id, child.containerBlockID == owner,
                  child.breadcrumbs == sequence.breadcrumbs + [id] else { return false }
            result.append(.init(id: id, containerBlockID: owner, title: title))
            return true
        }

        for block in sequence.blocks {
            switch block.content {
            case .quote(let geometry, let id):
                guard geometry.blockID == block.id, id == .quote(block.id) else { return nil }
                quoteOrdinal += 1
                let title = strings.readerQuote(ordinal: quoteCount > 1 ? quoteOrdinal : nil)
                guard append(id, owner: block.id, title: title) else { return nil }
            case .list(let geometry, let ids):
                guard geometry.blockID == block.id,
                      geometry.items.count == ids.count else { return nil }
                for (offset, item) in geometry.items.enumerated() {
                    let id = ids[offset]
                    guard id == .listItem(item.id) else { return nil }
                    let title: String
                    switch item.originalMarker {
                    case .ordered:
                        title = strings.readerItem(marker: item.originalMarker.text)
                    case .bullet:
                        title = strings.readerItem(number: offset + 1)
                    }
                    guard append(id, owner: block.id, title: title) else { return nil }
                }
            case .leaf, .endnote:
                // No synthetic focus targets, including endnote bodies.
                break
            }
        }
        return result
    }

    private static func makeSnapshot(plan: SemanticCompoundCompositionPlan,
        preparation: NativeSemanticFocusedPreparation,
        strings: SemanticAccessibilityStrings) -> NativeSemanticNavigationSnapshot? {
        guard preparation.revision == plan.revision,
              preparation.selection == plan.selection, preparation.documentRoot == plan.root,
              let original = plan.sequence(preparation.focus),
              let visible = preparation.sequence(preparation.focus),
              visible.breadcrumbs == original.breadcrumbs,
              original.breadcrumbs.first == plan.root,
              original.breadcrumbs.last == preparation.focus else { return nil }

        var breadcrumbs: [NativeSemanticNavigationDestination] = [
            .init(id: plan.root, containerBlockID: nil, title: strings.readerDocument)
        ]
        for id in original.breadcrumbs.dropFirst() {
            guard let parent = breadcrumbs.last?.id,
                  let offered = directDestinations(in: plan, sequenceID: parent, strings: strings),
                  let destination = offered.first(where: { $0.id == id }) else { return nil }
            breadcrumbs.append(destination)
        }

        guard let destinations = directDestinations(in: plan, sequenceID: preparation.focus,
                strings: strings),
              destinations.allSatisfy({ preparation.sequence($0.id) != nil }) else { return nil }
        return .init(token: UUID(), preparation: preparation,
            breadcrumbs: breadcrumbs, destinations: destinations)
    }

    /// Select only actual inline occurrences in the target subtree from
    /// the already admitted immutable session input. No path-prefix test
    /// or resource request confers authority; the renderer checks again.
    private static func scopedBindings(_ bindings: [PreparedNodeID: NativeInlineAttachment],
        in plan: SemanticCompoundCompositionPlan, focusing target: SemanticBlockSequenceID)
        -> [PreparedNodeID: NativeInlineAttachment]? {
        guard plan.sequence(target) != nil else { return nil }
        if target == plan.root || bindings.isEmpty { return bindings }
        var pending = [target]
        var visited = Set<SemanticBlockSequenceID>()
        var scoped: [PreparedNodeID: NativeInlineAttachment] = [:]

        func collect(_ text: InlineTextProjection) -> Bool {
            for run in text.runs {
                guard let binding = bindings[run.id] else { continue }
                guard run.id.revision == plan.revision,
                      (run.role == .imageFallback && run.image != nil) ||
                      (run.role == .mathInline && run.formula != nil),
                      scoped.updateValue(binding, forKey: run.id) == nil else { return false }
            }
            return true
        }

        while let id = pending.popLast() {
            guard visited.insert(id).inserted, let sequence = plan.sequence(id) else { return nil }
            for entry in sequence.blocks {
                switch entry.content {
                case .quote(_, let child):
                    pending.append(child)
                case .list(_, let children):
                    pending.append(contentsOf: children.reversed())
                case .endnote(_, let child):
                    pending.append(child)
                case .leaf:
                    switch entry.block.content {
                    case .paragraph(let text), .heading(_, let text):
                        guard collect(text) else { return nil }
                    case .table(let table):
                        for row in table.rows {
                            for cell in row.cells {
                                guard collect(cell.content) else { return nil }
                            }
                        }
                    case .quote, .list:
                        return nil
                    default:
                        break
                    }
                }
            }
        }
        return scoped
    }
}

/// Native interactive chrome for the admitted reader. The surrounding host
/// owns scrolling, document identity and session replacement. No gestures,
/// animation or app-specific navigation stack in this first slice.
@MainActor
package struct NativeSemanticReaderNavigationView: View {
    package let session: NativeSemanticReaderNavigation
    @State private var refusedToken: UUID?
    private var strings: SemanticAccessibilityStrings { session.strings }

    package init(session: NativeSemanticReaderNavigation) {
        self.session = session
    }

    package var body: some View {
        let current = session.snapshot
        if let sequence = current.preparation.sequence(current.preparation.focus) {
            VStack(alignment: .leading, spacing: 10) {
                boundedRow {
                    HStack(spacing: 8) {
                        Button {
                            perform(.back, from: current.token)
                        } label: {
                            Label(strings.readerBack, systemImage: "chevron.left")
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .disabled(!current.canGoBack)
                        .accessibilityLabel(Text(verbatim: strings.readerBackToParent))

                        ForEach(current.breadcrumbs) { crumb in
                            if crumb.id != current.breadcrumbs.first?.id {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            if crumb.id == current.preparation.focus {
                                Text(verbatim: crumb.title)
                                    .font(.subheadline.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                            } else {
                                Button {
                                    perform(.ancestor(crumb.id), from: current.token)
                                } label: {
                                    Text(verbatim: crumb.title).frame(minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityHint(Text(verbatim: strings.readerReturnHint))
                            }
                        }
                    }
                }

                if !current.destinations.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: strings.readerFocusOn)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        boundedRow {
                            HStack(spacing: 8) {
                                ForEach(current.destinations) { destination in
                                    Button {
                                        perform(.enter(destination.id), from: current.token)
                                    } label: {
                                        Label {
                                            Text(verbatim: destination.title)
                                        } icon: {
                                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        }
                                        .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.bordered)
                                    .accessibilityHint(Text(verbatim: strings.readerFocusHint))
                                }
                            }
                        }
                    }
                }

                if refusedToken == current.token {
                    Text(verbatim: strings.readerFocusRefused)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Divider()
                NativeSemanticFocusedSequenceView(preparation: current.preparation)
            }
            .frame(width: CGFloat(sequence.availableWidth), alignment: .leading)
        } else {
            // The initializer and transitions admit a complete snapshot.
            // If that invariant is ever violated, fail visibly.
            Text(verbatim: strings.readerUnavailable)
                .foregroundStyle(.secondary)
        }
    }

    /// Short rows are ordinary native controls. Long trails and child
    /// choices scroll horizontally instead of widening the reading column.
    private func boundedRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            content().fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal, showsIndicators: false) {
                content().fixedSize(horizontal: true, vertical: false)
            }
            .frame(height: 52)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func perform(_ action: NativeSemanticNavigationAction, from token: UUID) {
        do {
            refusedToken = try session.perform(action, from: token) ? nil : token
        } catch {
            // Do not discard the current reader or expose provider data.
            refusedToken = token
        }
    }
}
