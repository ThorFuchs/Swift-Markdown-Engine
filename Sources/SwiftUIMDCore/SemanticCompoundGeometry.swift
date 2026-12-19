// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A request for an ordinary structural list marker, not a generated
/// source token, synthetic occurrence ID or already formatted counter.
package struct SemanticOrdinaryMarkerRequest: Equatable, Sendable {
    package let kind: SemanticStyleContract.StyleMarkerKind
    package let typography: SemanticTypographyValue
    package let foreground: SemanticForegroundValue
}

/// A read-only task marker request. V1 has no editable checkbox slot.
/// V2 retains actual checked state and admitted explicit paint/size.
package enum SemanticTaskMarkerRequest: Equatable, Sendable {
    case legacy(checked: Bool)
    case styled(checked: Bool, size: Double,
                foreground: SemanticStyleContract.ResolvedThemeColor,
                surface: SemanticSurfacePaint)
}

package struct SemanticListItemGeometry: Equatable, Sendable {
    package let id: PreparedNodeID
    package let originalMarker: ListDisplayMarker
    package let checked: Bool?
    package let childIDs: [PreparedNodeID]
    package let gapBefore: Double
    package let ordinaryMarker: SemanticOrdinaryMarkerRequest?
    package let taskMarker: SemanticTaskMarkerRequest?
}

package struct SemanticListGeometry: Equatable, Sendable {
    package let blockID: PreparedNodeID
    package let role: SemanticStyleContract.DocumentStyleRole
    package let tight: Bool
    package let spacing: SemanticLocalBlockSpacing
    package let indent: Double
    package let markerPosition: SemanticStyleContract.StyleMarkerPosition
    package let items: [SemanticListItemGeometry]
}

package struct SemanticQuoteGeometry: Equatable, Sendable {
    package let blockID: PreparedNodeID
    package let childIDs: [PreparedNodeID]
    package let spacing: SemanticLocalBlockSpacing
    package let railWidth: Double
    package let railColor: SemanticStyleContract.ResolvedThemeColor
    package let paddingStart: Double
    package let paddingEnd: Double
    package let paddingBlock: Double
    package let surface: SemanticSurfacePaint
}

/// Immediate logical requests from actual indexed compounds. No rendered
/// counter strings, synthetic occurrence IDs, recursive view preparation
/// or source parsing. The caller owns the later placement policy.
package enum SemanticCompoundGeometry {
    private typealias Contract = SemanticStyleContract
    private typealias Role = Contract.DocumentStyleRole

    private static func pixels(_ value: Contract.ResolvedLength) -> Double {
        value.value * (value.unit == .rem ? Contract.rootFontPixels : 1)
    }

    package static func list(_ block: BlockDisplayProjection, context: SemanticRoleContextIndex,
                            selection: SemanticStyleSelection) -> SemanticListGeometry? {
        guard case .list(let list) = block.content,
              let path = context.rolePath(for: block.id) else { return nil }
        let role: Role
        switch list.style {
        case .bullet: role = .unorderedList
        case .ordered: role = .orderedList
        }
        guard path.last == role,
              let layout = selection.resolvedMode.style(for: role)?.layout,
              let local = SemanticGeometryProjection.blockSpacing(selection: selection, role: role)
        else { return nil }
        let mode = selection.resolvedMode
        let modern = selection.snapshot.theme.profile == .markdownV2
        let markerRole: Role = role == .orderedList ? .orderedMarker : .unorderedMarker
        guard let markerKind = mode.style(for: markerRole)?.marker,
              markerKind.isAllowed(for: markerRole) else { return nil }
        let parent = path.dropLast().last
        let nested = parent == .listItem || parent == .taskListItem
        let spacing = SemanticLocalBlockSpacing(before: local.before,
            after: nested && layout.after == nil ? 0 : local.after)

        var items: [SemanticListItemGeometry] = []
        items.reserveCapacity(list.items.count)
        for (ordinal, item) in list.items.enumerated() {
            let itemRole: Role = item.checked == nil ? .listItem : .taskListItem
            let itemPath = path + [itemRole]
            guard context.rolePath(for: item.id) == itemPath else { return nil }
            // Children can include a typed rich fence with two trailing
            // roles. Check its immediate structural prefix, not a made-up
            // child role or a second source-derived traversal.
            for child in item.blocks {
                guard let childPath = context.rolePath(for: child.id),
                      childPath.count > itemPath.count,
                      childPath.starts(with: itemPath) else { return nil }
            }
            let gapRole: Role = modern && item.checked != nil ? .taskListItem : .listItem
            let gap = ordinal == 0 ? 0 : mode.style(for: gapRole)?.layout.itemSpacing.map(pixels) ?? 4
            let ordinary: SemanticOrdinaryMarkerRequest?
            if item.checked == nil || (!modern && role == .orderedList) {
                let markerPath = itemPath + [markerRole]
                guard let typography = SemanticTypographyProjection.resolve(selection: selection, rolePath: markerPath),
                      let foreground = SemanticPaintProjection.foreground(selection: selection, rolePath: markerPath)
                else { return nil }
                ordinary = .init(kind: markerKind, typography: typography, foreground: foreground)
            } else {
                ordinary = nil
            }
            let task: SemanticTaskMarkerRequest?
            if let checked = item.checked {
                if modern {
                    let taskRole: Role = checked ? .checkedMarker : .uncheckedMarker
                    guard let style = mode.style(for: taskRole),
                          let size = style.size, let foreground = style.foreground,
                          let surface = style.surface else { return nil }
                    let scaled = pixels(size) * (Double(selection.adjustments.textPercent) / 100)
                    guard scaled.isFinite, scaled > 0 else { return nil }
                    task = .styled(checked: checked, size: scaled, foreground: foreground,
                                   surface: .explicit(surface))
                } else {
                    task = .legacy(checked: checked)
                }
            } else {
                task = nil
            }
            items.append(.init(id: item.id, originalMarker: item.marker, checked: item.checked,
                childIDs: item.blocks.map(\.id), gapBefore: gap,
                ordinaryMarker: ordinary, taskMarker: task))
        }
        return .init(blockID: block.id, role: role, tight: list.tight,
            spacing: spacing, indent: layout.indent.map(pixels) ?? 24,
            markerPosition: layout.markerPosition ?? .outside, items: items)
    }

    package static func quote(_ block: BlockDisplayProjection, context: SemanticRoleContextIndex,
                             selection: SemanticStyleSelection) -> SemanticQuoteGeometry? {
        guard case .quote(let children) = block.content,
              let path = context.rolePath(for: block.id), path.last == .quote,
              let spacing = SemanticGeometryProjection.blockSpacing(selection: selection, role: .quote)
        else { return nil }
        for child in children {
            guard let childPath = context.rolePath(for: child.id),
                  childPath.count > path.count, childPath.starts(with: path) else { return nil }
        }
        return .init(blockID: block.id, childIDs: children.map(\.id), spacing: spacing,
            railWidth: 3, railColor: selection.resolvedMode.accent,
            paddingStart: 16, paddingEnd: 0, paddingBlock: 8,
            surface: SemanticPaintProjection.surface(selection: selection, role: .quote))
    }
}
