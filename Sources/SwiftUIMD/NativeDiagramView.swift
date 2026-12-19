// SPDX-License-Identifier: Apache-2.0
import SwiftUI
import SwiftUIMDCore

private struct NativeDiagramLayoutKey: EnvironmentKey {
    static let defaultValue = NativeDiagramLayout.fit
}

extension EnvironmentValues {
    var nativeDiagramLayout: NativeDiagramLayout {
        get { self[NativeDiagramLayoutKey.self] }
        set { self[NativeDiagramLayoutKey.self] = newValue }
    }
}

extension View {
    /// Presentation-only preference. Does not rerun Mermaid or change
    /// formula layout. Fit remains the compatibility default.
    public func nativeDiagramLayout(_ layout: NativeDiagramLayout) -> some View {
        environment(\.nativeDiagramLayout, layout)
    }
}

/// The already admitted vector PDF stays the artwork authority. Natural
/// width uses a native scrolling viewport instead of reducing text to an
/// unreadable size; no SVG interpretation, raster conversion or typesetting.
package struct NativeDiagramView: View {
    package let artwork: NativeRichPDF
    package let layout: NativeDiagramLayout

    package init(artwork: NativeRichPDF, layout: NativeDiagramLayout = .fit) {
        self.artwork = artwork
        self.layout = layout
    }

    package var body: some View {
        if layout == .fit {
            NativeRichPDFView(artwork: artwork)
        } else {
            ViewThatFits(in: .horizontal) {
                naturalArtwork
                    .fixedSize(horizontal: true, vertical: true)
                ScrollView(.horizontal) {
                    naturalArtwork
                }
                .frame(height: CGFloat(artwork.height))
            }
        }
    }

    private var naturalArtwork: some View {
        NativeRichPDFView(artwork: artwork)
            .frame(width: CGFloat(artwork.width), height: CGFloat(artwork.height))
    }
}
