// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Effective inherited foreground, with explicit declaration provenance.
/// Logical sRGB only; no native paint, resource authority or color adaptation.
package struct SemanticForegroundValue: Equatable, Sendable {
    package let color: SemanticStyleContract.ResolvedThemeColor
    package let sourceRole: SemanticStyleContract.DocumentStyleRole
}

/// Local paint declaration, not an inherited text property. Table-row
/// striping and gradient geometry are later renderer responsibilities.
package enum SemanticSurfacePaint: Equatable, Sendable {
    case documentPaper(SemanticStyleContract.ResolvedThemeColor)
    case explicit(SemanticStyleContract.ResolvedThemeSurface)
    case paletteDefault(SemanticStyleContract.ResolvedThemeColor)
    case transparent
    case notApplicable
    case outsideProfile
    case reserved
}

/// Portable logical paint from an admitted snapshot. No native rendering,
/// contrast adaptation, token lookup or second contextual cascade.
package enum SemanticPaintProjection {
    package static func foreground(selection: SemanticStyleSelection,
        rolePath: [SemanticStyleContract.DocumentStyleRole]) -> SemanticForegroundValue? {
        guard rolePath.first == .body,
              !rolePath.dropFirst().contains(.body),
              !rolePath.contains(.paper) else { return nil }
        let declarations = SemanticTextContextDeclarations(selection: selection,
                                                            rolePath: rolePath)
        // The admitted body has an explicit foreground. Do not substitute
        // the mode's auxiliary ink palette when the body value differs.
        guard let owner = declarations.sourceRole(for: .foreground),
              let color = selection.resolvedMode.style(for: owner)?.foreground else { return nil }
        return .init(color: color, sourceRole: owner)
    }

    package static func surface(selection: SemanticStyleSelection,
        role: SemanticStyleContract.DocumentStyleRole) -> SemanticSurfacePaint {
        let mode = selection.resolvedMode
        if role == .paper { return .documentPaper(mode.paper) }
        // Reuse the canonical property's admission classification.
        switch selection.snapshot.capability(role: role, property: .surface) {
        case .notApplicable: return .notApplicable
        case .outsideProfile: return .outsideProfile
        case .reserved: return .reserved
        case .pendingProjection: break
        }
        if let fill = mode.style(for: role)?.surface { return .explicit(fill) }
        switch role {
        case .quote: return .paletteDefault(mode.paper)
        case .code: return .paletteDefault(mode.code)
        default: return .transparent
        }
    }
}
