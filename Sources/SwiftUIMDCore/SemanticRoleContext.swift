// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Snapshot-local context index derived solely from a prepared display
/// document. The document body is the text root; paper is not a text
/// ancestor. Includes displayed blocks, items, rows, cells and inline
/// leaves, not synthetic markers, inline wrappers or image-alt descendants.
/// Deferred content contributes its visible placeholder only. Traversal
/// and path length are bounded by the admitted preparation tree.
package struct SemanticRoleContextIndex: Sendable {
    package let revision: UUID
    private let paths: [PreparedNodeID: [SemanticStyleContract.DocumentStyleRole]]
    /// Validated pinned-producer endnote numbering; nil when the actual
    /// definition/reference shape is refused (notes then stay deferred).
    package let endnotes: SemanticEndnoteIndex?
    /// Exact typed raw HTML literals; nil when the inventory is refused.
    package let rawHTML: RawHTMLHighlightInventory?
    /// Top-level blocks that only mark pages for exports.
    private let pageMarks: Set<PreparedNodeID>
    /// NR10.5 R1: the special-content admission the roles were derived with.
    package let admission: SpecialContentAdmission

    package init(_ prepared: PreparedDisplayDocument, admission: SpecialContentAdmission = .standard) {
        revision = prepared.revision
        self.admission = admission
        var paths: [PreparedNodeID: [SemanticStyleContract.DocumentStyleRole]] = [:]
        var definitions: [PreparedNodeID: [PreparedBlock]] = [:]
        for block in prepared.document.blocks {
            if case .footnoteDefinition(_, let blocks) = block.content {
                definitions[block.id] = blocks
            }
        }
        for block in prepared.blocks {
            Self.collect(block, parent: [.body], admission: admission, into: &paths)
            // Actual definition bodies keep their own retained blocks in
            // the footnote context; never a synthetic or relocated node.
            if case .deferred(let preview) = block.content, preview.kind == .footnote,
               let children = definitions[block.id] {
                for child in children {
                    Self.collect(BlockDisplayProjection(child, configuration: prepared.document.configuration),
                        parent: [.body, .footnote], admission: admission, into: &paths)
                }
            }
        }
        self.paths = paths
        pageMarks = Set(prepared.document.blocks.lazy.filter(\.isPageMark).map(\.id))
        endnotes = SemanticEndnoteIndex.prepare(prepared)
        rawHTML = RawHTMLHighlightInventory.prepare(prepared)
    }

    /// Admitted numbered reference for an actual inline occurrence.
    package func endnoteReference(for id: PreparedNodeID) -> SemanticEndnoteReference? {
        guard id.revision == revision else { return nil }
        return endnotes?.reference(for: id)
    }

    /// Exact typed raw HTML literal for an actual block/inline occurrence.
    package func rawHTMLSource(for id: PreparedNodeID) -> RawHTMLHighlightSource? {
        guard id.revision == revision else { return nil }
        return rawHTML?.source(for: id)
    }

    /// Whether a block only marks pages for exports; see ``PreparedBlock/isPageMark``.
    package func isPageMark(_ id: PreparedNodeID) -> Bool { pageMarks.contains(id) }

    /// Foreign revisions and IDs without a displayed occurrence refuse.
    package func rolePath(for id: PreparedNodeID) -> [SemanticStyleContract.DocumentStyleRole]? {
        guard id.revision == revision else { return nil }
        return paths[id]
    }

    private typealias Role = SemanticStyleContract.DocumentStyleRole

    private static func collect(_ text: InlineTextProjection, parent: [Role],
                                into paths: inout [PreparedNodeID: [Role]]) {
        for run in text.runs {
            paths[run.id] = parent + run.semanticRolePath
        }
    }

    private static func heading(_ level: Int) -> Role {
        switch level {
        case 1: .h1
        case 2: .h2
        case 3: .h3
        case 4: .h4
        case 5: .h5
        case 6: .h6
        // Preparation already refuses invalid heading levels.
        default: .unsupportedContent
        }
    }

    private static func collect(_ block: BlockDisplayProjection, parent: [Role], admission: SpecialContentAdmission,
                                into paths: inout [PreparedNodeID: [Role]]) {
        let path: [Role]
        switch block.content {
        case .paragraph(let text):
            path = parent + [.paragraph]
            collect(text, parent: path, into: &paths)
        case .heading(let level, let text):
            path = parent + [heading(level)]
            collect(text, parent: path, into: &paths)
        case .quote(let children):
            path = parent + [.quote]
            for child in children {
                collect(child, parent: path, admission: admission, into: &paths)
            }
        case .list(let list):
            let role: Role
            switch list.style {
            case .bullet: role = .unorderedList
            case .ordered: role = .orderedList
            }
            path = parent + [role]
            for item in list.items {
                let itemPath = path + [item.checked == nil ? .listItem : .taskListItem]
                paths[item.id] = itemPath
                for child in item.blocks {
                    collect(child, parent: itemPath, admission: admission, into: &paths)
                }
            }
        case .table(let table):
            path = parent + [.table]
            for row in table.rows {
                let rowPath = path + [row.isHeader ? .tableHeaderRow : .tableBodyRow]
                paths[row.id] = rowPath
                for cell in row.cells {
                    let cellPath = rowPath + [row.isHeader ? .tableHeader : .tableBodyCell]
                    paths[cell.id] = cellPath
                    collect(cell.content, parent: cellPath, into: &paths)
                }
            }
        case .code(let code):
            // Keep the code fallback context. Reuse the existing typed
            // rich admission (no source scanning), catalog the rich role
            // without granting rendering capability.
            // NR10.5 R1: an admitted display formula fence keeps the
            // display-math role; every other admitted fence is a diagram.
            switch admission.kind(for: code) {
            case .mathDisplay?: path = parent + [.code, .displayMath]
            case .some: path = parent + [.code, .diagram]
            case nil: path = parent + [.code]
            }
        case .mathDisplay:
            path = parent + [.displayMath]
        case .thematicBreak:
            path = parent + [.thematicBreak]
        case .deferred(let preview):
            path = parent + [preview.kind == .footnote ? .footnote : .unsupportedContent]
        }
        paths[block.id] = path
    }
}

/// A shared property-level cascade step. Local declarations belong to
/// this element; direct paragraph overrides inherit the parent's already
/// computed value. Keeping those categories separate is essential for
/// relative font weight, where reapplying a parent declaration is wrong.
struct SemanticTextContextCascade {
    typealias Role = SemanticStyleContract.DocumentStyleRole
    typealias Property = SemanticStyleContract.DocumentStyleProperty
    typealias Style = SemanticStyleContract.ResolvedSemanticStyle

    struct Step {
        let role: Role
        let owners: [Property: Role]
        let inheritedFromParent: Set<Property>
    }

    let styles: [Role: Style]

    init(selection: SemanticStyleSelection) {
        styles = Dictionary(uniqueKeysWithValues: selection.resolvedMode.styles
            .filter { $0.role.isEditableInCurrentProfile }
            .map { ($0.role, $0) })
    }

    private func local(_ role: Role) -> [Property: Role] {
        guard let style = styles[role] else { return [:] }
        let specified = style.specifiedProperties
        let properties: [Property] = [.font, .foreground, .size, .weight, .slant]
        return Dictionary(uniqueKeysWithValues: properties.compactMap { property in
            specified.contains(property) ? (property, role) : nil
        })
    }

    func forEachStep(in rolePath: [Role], _ visit: (Step) -> Void) {
        var immediate: [Property: Role] = [:]
        var previous: Role?
        for role in rolePath {
            var declarations = local(role)
            if role == .taskListItem {
                // Same-element overlay, not another nesting level.
                // Structural task role exists even in v1.
                declarations = local(.listItem).merging(declarations) { _, task in task }
            }
            var inherited: Set<Property> = []
            if role == .paragraph,
               previous == .quote || previous == .listItem || previous == .taskListItem {
                // Direct parent overrides only its own explicit properties.
                inherited = Set(immediate.keys)
                declarations.merge(immediate) { _, parent in parent }
            }
            visit(.init(role: role, owners: declarations, inheritedFromParent: inherited))
            immediate = declarations
            previous = role
        }
    }
}

/// Provenance of explicit inheritable text declarations, not computed
/// native typography. Nil means no explicit owner in the admitted context.
/// Relative weights, decoration painting, defaults and geometry are separate.
/// Task overlay follows the accepted NR09B native contract (list-item base);
/// the pinned CSS projector's nil task values emit inherit, not that overlay.
/// This difference is tracked for NR09D, not represented as renderer parity.
package struct SemanticTextContextDeclarations: Sendable {
    private typealias Role = SemanticStyleContract.DocumentStyleRole
    private typealias Property = SemanticStyleContract.DocumentStyleProperty
    private let owners: [Property: Role]

    package init(selection: SemanticStyleSelection,
                rolePath: [SemanticStyleContract.DocumentStyleRole]) {
        let cascade = SemanticTextContextCascade(selection: selection)
        var effective: [Property: Role] = [:]
        cascade.forEachStep(in: rolePath) { step in
            effective.merge(step.owners) { _, closer in closer }
        }
        owners = effective
    }

    package func sourceRole(for property: SemanticStyleContract.DocumentStyleProperty)
        -> SemanticStyleContract.DocumentStyleRole? {
        owners[property]
    }
}
