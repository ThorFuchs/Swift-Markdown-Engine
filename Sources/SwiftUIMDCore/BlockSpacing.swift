// SPDX-License-Identifier: Apache-2.0

/// Nonnegative, finite point distances, bounded to keep layout arithmetic safe.
package struct BlockSpacing: Sendable, Equatable {
    package let before: Double
    package let after: Double

    package init?(before: Double, after: Double) {
        guard before.isFinite, after.isFinite,
              (0...4096).contains(before), (0...4096).contains(after) else { return nil }
        self.before = before
        self.after = after
    }

    package static let zero = Self(before: 0, after: 0)!
}

/// A deliberate sibling-spacing contract, not full CSS margin collapse.
/// The host owns outer padding; each interior gap is applied exactly once.
/// NR09E: native sequences use `.collapsed` through `SemanticSequenceSpacing`.
package enum BlockSpacingPolicy: Sendable, Equatable {
    case collapsed
    case additive

    package func gap(after previous: BlockSpacing, before next: BlockSpacing) -> Double {
        switch self {
        case .collapsed: max(previous.after, next.before)
        case .additive: previous.after + next.before
        }
    }

    package func gapsBefore(_ spacings: [BlockSpacing]) -> [Double] {
        guard !spacings.isEmpty else { return [] }
        return [0] + zip(spacings, spacings.dropFirst()).map { gap(after: $0.0, before: $0.1) }
    }
}

/// NR09E: how a block sequence treats the outer spacing of its first and
/// last child, following the donor's CSS box model.
package enum SemanticSequenceEdges: Sendable, Equatable {
    /// Root document: the host owns outer padding (CSS margins of the first
    /// and last child collapse through the main box).
    case suppressed
    /// Padded containers such as a quote: edge spacing stays inside.
    case retained
    /// List items and endnote bodies: a paragraph as first or last child has
    /// no edge spacing (donor `li > p:first-child` / `li > p:last-child`);
    /// other children keep it.
    case paragraphsSuppressed

    package static func edges(for sequence: SemanticBlockSequenceID) -> Self {
        switch sequence {
        case .document: .suppressed
        case .quote: .retained
        case .listItem, .footnote: .paragraphsSuppressed
        }
    }
}

/// NR09E: one child's own local spacing request and whether it is a
/// paragraph (for the list-item edge rule).
package struct SemanticSequenceSpacingEntry: Sendable, Equatable {
    package let spacing: SemanticLocalBlockSpacing
    package let isParagraph: Bool

    package init(spacing: SemanticLocalBlockSpacing, isParagraph: Bool) {
        self.spacing = spacing
        self.isParagraph = isParagraph
    }
}

/// NR09E: effective outer spacing per child, so that applying each child's
/// before/after additively yields collapsed sibling gaps
/// (max(previous.after, next.before)) and the container's edge rule.
/// Each interior gap is carried once, by the later child's `before`.
package enum SemanticSequenceSpacing {
    package static func placements(_ entries: [SemanticSequenceSpacingEntry],
        edges: SemanticSequenceEdges) -> [SemanticLocalBlockSpacing] {
        guard !entries.isEmpty else { return [] }
        func edge(_ entry: SemanticSequenceSpacingEntry, _ value: Double) -> Double {
            switch edges {
            case .suppressed: 0
            case .retained: value
            case .paragraphsSuppressed: entry.isParagraph ? 0 : value
            }
        }
        let last = entries.count - 1
        return entries.indices.map { index in
            let entry = entries[index]
            let before = index == 0
                ? edge(entry, entry.spacing.before)
                : max(entries[index - 1].spacing.after, entry.spacing.before)
            let after = index == last ? edge(entry, entry.spacing.after) : 0
            return SemanticLocalBlockSpacing(before: before, after: after)
        }
    }
}
