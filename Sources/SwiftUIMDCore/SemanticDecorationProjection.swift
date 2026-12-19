// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Decoration coverage, not inherited text-decoration-line. Explicit
/// none introduces no line but cannot erase an ancestor's painted line.
/// Strike is structural Markdown, including v1. Repeated roles retained.
package struct SemanticInlineDecoration: Equatable, Sendable {
    package let underlineSources: [SemanticStyleContract.DocumentStyleRole]
    package let strike: Bool
}

/// Local two-stop gradient axis in native logical coordinates, with the
/// center at (width/2, height/2), x right, y down, 0 degrees right.
/// Endpoints can extend outside the rect. No pixel or native rendering.
package struct SemanticGradientAxis: Equatable, Sendable {
    package let startX: Double
    package let startY: Double
    package let endX: Double
    package let endY: Double

    /// The full projected span of the rectangle lies between the stops.
    /// Coordinates stay in the actual native logical coordinate space.
    package static func resolve(width: Double, height: Double, degrees: Double) -> Self? {
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              degrees.isFinite, (-360...360).contains(degrees) else { return nil }
        let angle = degrees.truncatingRemainder(dividingBy: 360) * (.pi / 180)
        let dx = cos(angle)
        let dy = sin(angle)
        let cx = width / 2
        let cy = height / 2
        let halfSpan = abs(dx) * cx + abs(dy) * cy
        let x = dx * halfSpan
        let y = dy * halfSpan
        let axis = Self(startX: cx - x, startY: cy - y, endX: cx + x, endY: cy + y)
        guard [axis.startX, axis.startY, axis.endX, axis.endY].allSatisfy({ $0.isFinite }),
              axis.startX != axis.endX || axis.startY != axis.endY else { return nil }
        return axis
    }
}

package enum SemanticDecorationProjection {
    /// Each admitted underline contributes painted coverage. Neither a
    /// descendant's explicit none nor an absent declaration removes it.
    /// No implicit UA default link decoration.
    package static func resolve(selection: SemanticStyleSelection,
        rolePath: [SemanticStyleContract.DocumentStyleRole]) -> SemanticInlineDecoration? {
        guard rolePath.first == .body,
              !rolePath.dropFirst().contains(.body),
              !rolePath.contains(.paper) else { return nil }
        let active = Set(selection.snapshot.theme.profile.editableRoles)
        let mode = selection.resolvedMode
        let sources = rolePath.filter { role in
            active.contains(role) && mode.style(for: role)?.text.decoration == .underline
        }
        return .init(underlineSources: sources, strike: rolePath.contains(.strikethrough))
    }
}
