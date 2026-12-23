// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Prepared geometry for an actual list item. The sequence identifies its
/// already prepared children; no marker or synthetic paragraph is inserted.
package struct NativeSemanticListItemPlacement: Identifiable {
    package let geometry: SemanticListItemGeometry
    package var id: PreparedNodeID { geometry.id }
    package let sequence: SemanticBlockSequenceID
    package let marker: NativeSemanticMarkerPreparation
}

package struct NativeSemanticListPlacement {
    package let geometry: SemanticListGeometry
    package let availableWidth: Double
    package let effectiveIndent: Double
    package let markerGap: Double
    package let childWidth: Double
    package let items: [NativeSemanticListItemPlacement]
    /// NR09E: the item paragraph's half-leading, so the top-aligned marker
    /// keeps its position relative to the first line box.
    package var markerTopInset: Double = 0
}

package struct NativeSemanticQuotePlacement {
    package let geometry: SemanticQuoteGeometry
    package let sequence: SemanticBlockSequenceID
    package let availableWidth: Double
    package let childWidth: Double
    package let surface: NativeSemanticSurfaceView
    package let railColor: Color
}

/// Scoped placement boundary: caller owns the admitted semantic context and
/// supplies actual sequence identities. Native marker measurement and local
/// geometry preparation happen outside body. No parsing or resource access.
@MainActor
package enum NativeSemanticCompoundPlacementRenderer {
    package static func prepareList(_ geometry: SemanticListGeometry,
        itemSequences: [SemanticBlockSequenceID], availableWidth: Double,
        markerTopInset: Double = 0)
        -> NativeSemanticListPlacement? {
        let gap = 9.0
        guard validWidth(availableWidth), geometry.markerPosition == .outside,
              validExtent(geometry.indent), validSpacing(geometry.spacing),
              itemSequences.count == geometry.items.count,
              itemSequences == geometry.items.map({ .listItem($0.id) }),
              Set(itemSequences).count == itemSequences.count,
              validExtent(markerTopInset) else { return nil }

        var items: [NativeSemanticListItemPlacement] = []
        items.reserveCapacity(geometry.items.count)
        var widest = 0.0
        for (index, item) in geometry.items.enumerated() {
            guard item.id.revision == geometry.blockID.revision,
                  item.childIDs.allSatisfy({ $0.revision == geometry.blockID.revision }),
                  validExtent(item.gapBefore), index != 0 || item.gapBefore == 0,
                  let marker = NativeSemanticMarkerRenderer.prepare(item,
                    position: index + 1, of: geometry.items.count),
                  let width = markerWidth(marker) else { return nil }
            widest = max(widest, width)
            items.append(.init(geometry: item, sequence: itemSequences[index], marker: marker))
        }
        let indent = max(geometry.indent, widest + gap)
        let childWidth = availableWidth - indent
        guard validWidth(childWidth) else { return nil }
        return .init(geometry: geometry, availableWidth: availableWidth,
            effectiveIndent: indent, markerGap: gap, childWidth: childWidth, items: items,
            markerTopInset: markerTopInset)
    }

    package static func prepareQuote(_ geometry: SemanticQuoteGeometry,
        sequence: SemanticBlockSequenceID, availableWidth: Double)
        -> NativeSemanticQuotePlacement? {
        guard validWidth(availableWidth), sequence == .quote(geometry.blockID),
              geometry.childIDs.allSatisfy({ $0.revision == geometry.blockID.revision }),
              Set(geometry.childIDs).count == geometry.childIDs.count,
              validSpacing(geometry.spacing), validExtent(geometry.paddingStart),
              validExtent(geometry.paddingEnd), validExtent(geometry.paddingBlock),
              validExtent(geometry.railWidth), geometry.railWidth <= geometry.paddingStart,
              geometry.railColor.rgb <= 0xFFFFFF,
              let surface = NativeSemanticSurfaceRenderer.prepare(geometry.surface) else { return nil }
        let childWidth = availableWidth - geometry.paddingStart - geometry.paddingEnd
        guard validWidth(childWidth) else { return nil }
        let rgb = geometry.railColor.rgb
        let color = Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        return .init(geometry: geometry, sequence: sequence, availableWidth: availableWidth,
            childWidth: childWidth, surface: surface, railColor: color)
    }
    private static func validExtent(_ value: Double) -> Bool {
        value.isFinite && value >= 0 && value <= SemanticTableTrackLayout.maximumExtent
    }

    private static func validWidth(_ value: Double) -> Bool {
        value > 0 && validExtent(value)
    }

    private static func validSpacing(_ value: SemanticLocalBlockSpacing) -> Bool {
        validExtent(value.before) && validExtent(value.after)
    }

    /// Ordinary bullets and counters are memoized by label, font and glyph
    /// size, the only inputs of their width (performance review P0-2).
    /// Task markers keep the direct measurement.
    private static func markerWidth(_ marker: NativeSemanticMarkerPreparation) -> Double? {
        guard marker.taskMarker == nil, let label = marker.ordinaryLabel,
              let font = marker.ordinaryFont?.font else { return measureMarkerWidth(marker) }
        let key = NativeSemanticMetricsCache.MarkerKey(label: String(describing: label), font: font,
            glyphSize: marker.ordinaryGlyphSizePoints)
        return NativeSemanticMetricsCache.markerWidth(key) { measureMarkerWidth(marker) }
    }

    private static func measureMarkerWidth(_ marker: NativeSemanticMarkerPreparation) -> Double? {
        let view = NativeSemanticMarkerView(preparation: marker)
        #if os(macOS)
        let host = NSHostingView(rootView: view)
        let width = Double(host.fittingSize.width)
        #elseif os(iOS)
        let host = UIHostingController(rootView: view)
        let width = Double(host.sizeThatFits(in: CGSize(width: 4096, height: 4096)).width)
        #else
        return nil
        #endif
        #if os(macOS) || os(iOS)
        guard validWidth(width) else { return nil }
        return ceil(width)
        #endif
    }
}

@MainActor
package struct NativeSemanticListPlacementView<Content: View>: View {
    package let preparation: NativeSemanticListPlacement
    @Environment(\.nativeSelectionFlow) private var flow
    private let content: (SemanticBlockSequenceID) -> Content

    package init(preparation: NativeSemanticListPlacement,
        @ViewBuilder content: @escaping (SemanticBlockSequenceID) -> Content) {
        self.preparation = preparation
        self.content = content
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(preparation.items) { item in
                HStack(alignment: .top, spacing: CGFloat(preparation.markerGap)) {
                    NativeSemanticMarkerView(preparation: item.marker)
                        .frame(width: CGFloat(preparation.effectiveIndent - preparation.markerGap),
                            alignment: .trailing)
                        .padding(.top, CGFloat(preparation.markerTopInset))
                    content(item.sequence)
                        .frame(width: CGFloat(preparation.childWidth), alignment: .leading)
                        .environment(\.nativeSelectionFlow, flow.entering(item, of: preparation.geometry.blockID))
                }
                .padding(.top, CGFloat(item.geometry.gapBefore))
            }
        }
        .frame(width: CGFloat(preparation.availableWidth), alignment: .leading)
        .padding(.top, CGFloat(preparation.geometry.spacing.before))
        .padding(.bottom, CGFloat(preparation.geometry.spacing.after))
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
    }
}

@MainActor
package struct NativeSemanticQuotePlacementView<Content: View>: View {
    package let preparation: NativeSemanticQuotePlacement
    private let content: (SemanticBlockSequenceID) -> Content

    package init(preparation: NativeSemanticQuotePlacement,
        @ViewBuilder content: @escaping (SemanticBlockSequenceID) -> Content) {
        self.preparation = preparation
        self.content = content
    }

    package var body: some View {
        content(preparation.sequence)
            .frame(width: CGFloat(preparation.childWidth), alignment: .leading)
            .padding(.leading, CGFloat(preparation.geometry.paddingStart))
            .padding(.trailing, CGFloat(preparation.geometry.paddingEnd))
            .padding(.vertical, CGFloat(preparation.geometry.paddingBlock))
            .frame(width: CGFloat(preparation.availableWidth), alignment: .leading)
            .background(preparation.surface)
            .overlay(alignment: .leading) {
                Rectangle().fill(preparation.railColor)
                    .frame(width: CGFloat(preparation.geometry.railWidth))
                    .accessibilityHidden(true)
            }
            .padding(.top, CGFloat(preparation.geometry.spacing.before))
            .padding(.bottom, CGFloat(preparation.geometry.spacing.after))
            .environment(\.layoutDirection, .leftToRight)
    }
}
