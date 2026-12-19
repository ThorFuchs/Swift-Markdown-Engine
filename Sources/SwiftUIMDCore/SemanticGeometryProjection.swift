// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Reading width request, not a measured line length. CSS ch means
/// zero-glyph advance units, not a promise of a character count.
package enum SemanticReadingMeasure: Equatable, Sendable {
    case logicalPixels(Double)
    case zeroAdvanceUnits(Int)
}

package struct SemanticReadingGeometry: Equatable, Sendable {
    package let measure: SemanticReadingMeasure
    package let leading: Double
    package let paragraphSpacing: Double
}

package enum SemanticLeadingSource: Equatable, Sendable {
    case windowAdjustment
    case role(SemanticStyleContract.DocumentStyleRole)
    case headingBaseline(SemanticStyleContract.DocumentStyleRole)
}

/// Effective unitless line-height request, not additional native lineSpacing.
package struct SemanticLeadingValue: Equatable, Sendable {
    package let ratio: Double
    package let source: SemanticLeadingSource
}

/// Local before/after requests. Not collapsed margins or sibling placement.
package struct SemanticLocalBlockSpacing: Equatable, Sendable {
    package let before: Double
    package let after: Double

    package init(before: Double, after: Double) {
        self.before = before
        self.after = after
    }
}

/// Logical geometry requests from the admitted selection, independent of
/// font resolution, measured layout, sibling placement and margin collapse.
/// Only the body-root/paper path boundary is validated here.
package enum SemanticGeometryProjection {
    private typealias Contract = SemanticStyleContract
    private typealias Role = Contract.DocumentStyleRole

    private static func pixels(_ length: Contract.ResolvedLength) -> Double {
        length.value * (length.unit == .rem ? Contract.rootFontPixels : 1)
    }

    package static func reading(selection: SemanticStyleSelection) -> SemanticReadingGeometry? {
        let layout = selection.resolvedMode.layout
        let measure: SemanticReadingMeasure
        if let units = selection.adjustments.width.characterMeasure {
            measure = .zeroAdvanceUnits(units)
        } else {
            measure = .logicalPixels(pixels(layout.measure))
        }
        return .init(measure: measure,
            leading: selection.adjustments.leading.ratio ?? layout.leading.ratio,
            paragraphSpacing: pixels(layout.paragraphSpacing))
    }

    package static func leading(selection: SemanticStyleSelection,
        rolePath: [SemanticStyleContract.DocumentStyleRole]) -> SemanticLeadingValue? {
        guard rolePath.first == .body,
              !rolePath.dropFirst().contains(.body),
              !rolePath.contains(.paper) else { return nil }

        let mode = selection.resolvedMode
        let active = Set(selection.snapshot.theme.profile.editableRoles)
        let adjustment = selection.adjustments.leading.ratio
        let readingRoles: Set<Role> = [.body, .paragraph, .quote, .listItem, .taskListItem]
        let directParents: Set<Role> = [.quote, .listItem, .taskListItem]

        func declared(_ role: Role) -> SemanticLeadingValue? {
            guard active.contains(role), let ratio = mode.style(for: role)?.layout.leading?.ratio else {
                return nil
            }
            return .init(ratio: ratio, source: .role(role))
        }

        func local(_ role: Role) -> SemanticLeadingValue? {
            if readingRoles.contains(role), let adjustment {
                // Structural task items remain reading roles even in v1.
                return .init(ratio: adjustment, source: .windowAdjustment)
            }
            if role == .taskListItem {
                // Same-element native overlay, not an extra ancestor.
                // An absent v2 task declaration retains the list-item base.
                return declared(.taskListItem) ?? declared(.listItem)
            }
            if let explicit = declared(role) { return explicit }
            if role.isHeading, active.contains(role) {
                // Pinned donor MarkdownStyleBaseline.headingLeading.
                return .init(ratio: 1.2, source: .headingBaseline(role))
            }
            return nil
        }

        // Admission guarantees the explicit body leading equals this mode
        // layout. No native font-height assumption is made.
        var effective = SemanticLeadingValue(ratio: mode.layout.leading.ratio, source: .role(.body))
        var previousRole: Role?
        var previousLocal: SemanticLeadingValue?
        for role in rolePath {
            let value = local(role)
            if role == .paragraph, let parent = previousRole,
               directParents.contains(parent), previousLocal != nil {
                // The direct parent has its own applicable declaration.
                // Keep its already computed value; do not reapply a
                // paragraph declaration or use a distant ancestor here.
            } else if let value {
                effective = value
            }
            previousRole = role
            previousLocal = value
        }
        return effective
    }

    package static func blockSpacing(selection: SemanticStyleSelection,
        role: SemanticStyleContract.DocumentStyleRole) -> SemanticLocalBlockSpacing? {
        guard selection.snapshot.theme.profile.editableRoles.contains(role),
              let layout = selection.resolvedMode.style(for: role)?.layout else { return nil }
        let paragraph = pixels(selection.resolvedMode.layout.paragraphSpacing)
        let defaults: (before: Double, after: Double)
        switch role {
        case .h1: defaults = (0, 24)
        case .h2: defaults = (32, 9.6)
        case .h3, .h4, .h5, .h6: defaults = (24, 12)
        case .paragraph, .quote, .orderedList, .unorderedList, .table, .code:
            defaults = (0, paragraph)
        case .thematicBreak:
            // V2 admission requires both values; never fabricate them.
            guard let before = layout.before, let after = layout.after else { return nil }
            return .init(before: pixels(before), after: pixels(after))
        default: return nil
        }
        // Pinned donor baseline and the final pre/list/table rules.
        // Explicit zero remains an override. No textPercent scaling.
        return .init(before: layout.before.map(pixels) ?? defaults.before,
                     after: layout.after.map(pixels) ?? defaults.after)
    }
}
