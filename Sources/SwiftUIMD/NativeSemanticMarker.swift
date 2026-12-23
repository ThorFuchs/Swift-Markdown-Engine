// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// One item-owned native marker preparation, never a new source ID.
/// Task state is immutable. V1 may retain an ordinary ordered marker
/// alongside the legacy read-only checkbox.
package struct NativeSemanticMarkerPreparation {
    package let itemID: PreparedNodeID
    package let ordinaryLabel: SemanticMarkerLabel?
    package let ordinaryFont: NativeSemanticFontResolution?
    package let ordinaryForeground: SemanticForegroundValue?
    package let ordinaryGlyphSizePoints: Double?
    package let taskMarker: SemanticTaskMarkerRequest?
    /// NR09C.4: 1-based item position and the list's item count.
    package let position: Int?
    package let count: Int?
    // Prepared once; no surface preparation in view body.
    fileprivate let taskSurface: NativeSemanticSurfaceView?
}

@MainActor
package enum NativeSemanticMarkerRenderer {
    package static func prepare(_ item: SemanticListItemGeometry,
        position: Int? = nil, of count: Int? = nil) -> NativeSemanticMarkerPreparation? {
        if position != nil || count != nil {
            guard let position, let count, count > 0, (1...count).contains(position) else { return nil }
        }
        var label: SemanticMarkerLabel?
        var font: NativeSemanticFontResolution?
        var foreground: SemanticForegroundValue?
        var glyphSize: Double?
        if let ordinary = item.ordinaryMarker {
            guard let value = SemanticMarkerFormatter.label(item.originalMarker, kind: ordinary.kind),
                  let plan = SemanticNativeFontPlan.resolve(ordinary.typography,
                    availableFamilies: NativeSemanticFontResolver.installedFamilies()),
                  let resolved = NativeSemanticFontResolver.resolve(plan),
                  ordinary.foreground.color.rgb <= 0xFFFFFF else { return nil }
            label = value
            font = resolved
            foreground = ordinary.foreground
            if case .bullet = value {
                glyphSize = resolved.plan.pointSize * 0.4
            }
        }
        var surface: NativeSemanticSurfaceView?
        switch item.taskMarker {
        case .styled(let checked, let size, let ink, let paint)?:
            guard item.checked == checked, label == nil, ink.rgb <= 0xFFFFFF,
                  size.isFinite, size > 0, size <= 128 * 1.35,
                  case .explicit = paint,
                  let prepared = NativeSemanticSurfaceRenderer.prepare(paint) else { return nil }
            surface = prepared
        case .legacy(let checked)?:
            guard item.checked == checked else { return nil }
        case nil:
            guard item.checked == nil, label != nil else { return nil }
        }
        return .init(itemID: item.id, ordinaryLabel: label, ordinaryFont: font,
            ordinaryForeground: foreground, ordinaryGlyphSizePoints: glyphSize,
            taskMarker: item.taskMarker, position: position, count: count,
            taskSurface: surface)
    }
}

extension NativeSemanticMarkerPreparation {
    /// NR09C.4: the marker's one spoken label, or nil without a position.
    package func spokenLabel(_ strings: SemanticAccessibilityStrings) -> String? {
        guard let position, let count else { return nil }
        var counter: String?
        if case .counter(let text, _)? = ordinaryLabel { counter = text }
        let checked: Bool?
        switch taskMarker {
        case .styled(let value, _, _, _)?, .legacy(let value)?: checked = value
        case nil: checked = nil
        }
        return strings.listItem(position: position, of: count, counter: counter, checked: checked)
    }
}

/// Opaque sRGB channels, same policy as the qualified semantic paint bridge.
private func markerColor(_ value: SemanticStyleContract.ResolvedThemeColor) -> Color {
    Color(.sRGB, red: Double((value.rgb >> 16) & 255) / 255,
        green: Double((value.rgb >> 8) & 255) / 255, blue: Double(value.rgb & 255) / 255)
}

@MainActor
package struct NativeSemanticMarkerView: View {
    package let preparation: NativeSemanticMarkerPreparation
    @Environment(\.nativeSemanticStrings) private var strings
    package init(preparation: NativeSemanticMarkerPreparation) {
        self.preparation = preparation
    }

    package var body: some View {
        Group {
            if preparation.ordinaryLabel != nil && preparation.taskMarker != nil {
                HStack(spacing: 5) { ordinary; task }
            } else if preparation.ordinaryLabel != nil {
                ordinary
            } else {
                task
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .modifier(NativeSemanticMarkerAccessibilityModifier(label: preparation.spokenLabel(strings)))
    }

    @ViewBuilder private var ordinary: some View {
        if let label = preparation.ordinaryLabel,
           let foreground = preparation.ordinaryForeground,
           let font = preparation.ordinaryFont {
            let color = markerColor(foreground.color)
            switch label {
            case .counter(let text, _):
                Text(verbatim: text).font(font.font).foregroundStyle(color)
            case .bullet(let kind):
                if let size = preparation.ordinaryGlyphSizePoints {
                    // The blank text gives the bullet the marker font's line,
                    // so it sits beside the item's first line like a counter:
                    // centred on half the x-height, about a quarter em.
                    let side = CGFloat(size), centre = CGFloat(font.plan.pointSize) * 0.26
                    Text(verbatim: " ").font(font.font).frame(width: side)
                        .overlay(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
                            bullet(kind, color: color, size: side)
                                .alignmentGuide(.firstTextBaseline) { $0.height / 2 + centre }
                        }
                        .accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder private func bullet(_ kind: SemanticStyleContract.StyleMarkerKind,
        color: Color, size: CGFloat) -> some View {
        switch kind {
        case .disc: Circle().fill(color).frame(width: size, height: size)
        case .circle: Circle().strokeBorder(color, lineWidth: 1).frame(width: size, height: size)
        case .square: Rectangle().fill(color).frame(width: size, height: size)
        default: EmptyView()
        }
    }

    @ViewBuilder private var task: some View {
        switch preparation.taskMarker {
        case .styled(let checked, let size, let foreground, _)?:
            let side = CGFloat(size)
            let ink = markerColor(foreground)
            let outline = RoundedRectangle(cornerRadius: min(2, side / 2))
            ZStack {
                if let surface = preparation.taskSurface {
                    surface.clipShape(outline)
                }
                outline.strokeBorder(ink, lineWidth: 1)
                if checked {
                    Path { path in
                        path.move(to: CGPoint(x: side * 0.24, y: side * 0.51))
                        path.addLine(to: CGPoint(x: side * 0.42, y: side * 0.68))
                        path.addLine(to: CGPoint(x: side * 0.76, y: side * 0.30))
                    }
                    .stroke(ink, style: StrokeStyle(lineWidth: min(2, side / 4),
                        lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: side, height: side)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: strings.task(checked: checked)))
        case .legacy(let checked)?:
            // Explicit v1 compatibility request: no v2 marker paint grant.
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(preparation.ordinaryFont?.font ?? .body)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(verbatim: strings.task(checked: checked)))
        case nil:
            EmptyView()
        }
    }
}

/// NR09C.4: with a known position the marker is one spoken element
/// ("Item 2 of 5, Checked task"); otherwise its parts speak as before.
private struct NativeSemanticMarkerAccessibilityModifier: ViewModifier {
    let label: String?

    func body(content: Content) -> some View {
        if let label {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: label))
        } else {
            content
        }
    }
}
