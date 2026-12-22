// SPDX-License-Identifier: Apache-2.0
import SwiftUI
import SwiftUIMDCore

struct HeadingView: View {
    let level: Int
    let text: NativeInlineText
    let containerID: PreparedNodeID

    var body: some View {
        MarkdownInlineView(content: text, containerID: containerID)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHeading(headingLevel)
    }

    private var headingLevel: AccessibilityHeadingLevel {
        switch level {
        case 1: .h1
        case 2: .h2
        case 3: .h3
        case 4: .h4
        case 5: .h5
        default: .h6
        }
    }
}
