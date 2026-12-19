// SPDX-License-Identifier: Apache-2.0
import Foundation

package enum SemanticParagraphAlignmentSource: Equatable, Sendable {
    case baseline
    case role(SemanticStyleContract.DocumentStyleRole)
}

package enum SemanticParagraphIndentSource: Equatable, Sendable {
    case baseline
    case paragraph
    case directListParagraph
}

/// Logical alignment is direction-relative. Table source alignment
/// remains physical and is owned by the table projection.
package struct SemanticParagraphHorizontalGeometry: Equatable, Sendable {
    package let blockID: PreparedNodeID
    package let alignment: SemanticStyleContract.StyleAlignment
    package let alignmentSource: SemanticParagraphAlignmentSource
    package let firstLineIndent: Double
    package let indentSource: SemanticParagraphIndentSource
}

/// Direction-relative paragraph requests with local ownership.
/// A task is a same-element overlay, not an additional ancestor.
/// The direct list paragraph indent reset is independent of alignment.
package enum SemanticParagraphHorizontalProjection {
    private typealias C = SemanticStyleContract
    private typealias Role = C.DocumentStyleRole

    package static func prepare(_ block: BlockDisplayProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection) -> SemanticParagraphHorizontalGeometry? {
        guard case .paragraph(let text) = block.content,
              let path = context.rolePath(for: block.id), path.last == .paragraph,
              let paragraph = selection.resolvedMode.style(for: .paragraph) else { return nil }
        for run in text.runs {
            guard context.rolePath(for: run.id) == path + run.semanticRolePath else { return nil }
        }
        let active = Set(selection.snapshot.theme.profile.editableRoles)
        let mode = selection.resolvedMode
        func declaration(_ role: Role) -> (C.StyleAlignment, Role)? {
            guard active.contains(role), let alignment = mode.style(for: role)?.layout.alignment else { return nil }
            return (alignment, role)
        }
        func local(_ role: Role) -> (C.StyleAlignment, Role)? {
            if role == .taskListItem { return declaration(.taskListItem) ?? declaration(.listItem) }
            return declaration(role)
        }

        var alignment = C.StyleAlignment.start
        var source = SemanticParagraphAlignmentSource.baseline
        var previous: Role?
        var previousDeclared = false
        for role in path {
            let value = local(role)
            let directItem = previous == .listItem || previous == .taskListItem
            if !(role == .paragraph && directItem && previousDeclared), let value {
                alignment = value.0
                source = .role(value.1)
            }
            previous = role
            previousDeclared = value != nil
        }
        let parent = path.dropLast().last
        let direct = parent == .listItem || parent == .taskListItem
        let indent: Double
        let indentSource: SemanticParagraphIndentSource
        if direct {
            indent = 0; indentSource = .directListParagraph
        } else if let value = paragraph.layout.firstLineIndent {
            indent = value.value * (value.unit == .rem ? C.rootFontPixels : 1)
            indentSource = .paragraph
        } else {
            indent = 0; indentSource = .baseline
        }
        return .init(blockID: block.id, alignment: alignment, alignmentSource: source,
            firstLineIndent: indent, indentSource: indentSource)
    }
}
