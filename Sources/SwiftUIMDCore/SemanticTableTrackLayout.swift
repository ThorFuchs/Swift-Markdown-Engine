// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Shared horizontal tracks for one actual v2 table. Widths include
/// cell padding, not the two outer rules. No internal vertical rules.
/// Coordinates are relative to the table content including its outer rule.
package struct SemanticTableTrackLayout: Equatable, Sendable {
    package let viewportWidth: Double
    package let contentWidth: Double
    package let ruleWidth: Double
    package let columnWidths: [Double]
    package let columnOrigins: [Double]
    package let requiresHorizontalScroll: Bool

    /// Explicit new layout budget. A refusal must retain the table in a
    /// visible compatibility/fallback path; never truncate its columns.
    package static let maximumColumns = 256
    package static let maximumExtent: Double = 65_536

    /// Intrinsic preferred and minimum tracks are supplied
    /// by the later native measurement stage. No font measurement here.
    package static func resolve(width: SemanticTableWidthRequest,
        availableWidth: Double, preferredColumnWidths: [Double],
        minimumColumnWidths: [Double], ruleWidth: Double) -> Self? {
        let count = preferredColumnWidths.count
        guard count > 0, count <= maximumColumns, count == minimumColumnWidths.count,
              availableWidth.isFinite, availableWidth > 0, availableWidth <= maximumExtent,
              ruleWidth.isFinite, ruleWidth > 0, ruleWidth <= maximumExtent / 2 else { return nil }

        let viewport: Double
        switch width {
        case .legacyIntrinsic:
            return nil
        case .fillAvailable:
            viewport = availableWidth
        case .maximumLogicalPixels(let cap):
            guard cap.isFinite, cap > 0, cap <= maximumExtent else { return nil }
            viewport = min(availableWidth, cap)
        }
        let rules = 2 * ruleWidth
        let interior = viewport - rules
        guard interior > 0 else { return nil }

        var preferredSum = 0.0
        var minimumSum = 0.0
        for (preferred, minimum) in zip(preferredColumnWidths, minimumColumnWidths) {
            guard preferred.isFinite, minimum.isFinite, minimum > 0,
                  preferred >= minimum, preferred <= maximumExtent else { return nil }
            preferredSum += preferred
            minimumSum += minimum
            guard preferredSum + rules <= maximumExtent,
                  minimumSum + rules <= maximumExtent else { return nil }
        }

        let tracks: [Double]
        let scroll = interior < minimumSum
        if scroll {
            tracks = minimumColumnWidths
        } else if interior >= preferredSum {
            let surplus = (interior - preferredSum) / Double(count)
            tracks = preferredColumnWidths.map { $0 + surplus }
        } else {
            // preferredSum > interior >= minimumSum; capacity is positive.
            let fraction = (interior - minimumSum) / (preferredSum - minimumSum)
            tracks = zip(preferredColumnWidths, minimumColumnWidths).map { preferred, minimum in
                minimum + (preferred - minimum) * fraction
            }
        }
        let content = scroll ? minimumSum + rules : viewport
        guard content.isFinite, content <= maximumExtent else { return nil }
        var origins: [Double] = []
        origins.reserveCapacity(count)
        var x = ruleWidth
        for track in tracks {
            guard track.isFinite, track > 0 else { return nil }
            origins.append(x)
            x += track
        }
        // Floating addition has bounded roundoff; retain the exact
        // requested viewport in the receipt, never hide real overflow.
        guard abs((x + ruleWidth) - content) <= 0.000001 else { return nil }
        return .init(viewportWidth: viewport, contentWidth: content,
            ruleWidth: ruleWidth, columnWidths: tracks, columnOrigins: origins,
            requiresHorizontalScroll: scroll)
    }
}
