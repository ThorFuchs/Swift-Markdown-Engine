// SPDX-License-Identifier: Apache-2.0
import SwiftUI
import SwiftUIMDCore

private struct MarkdownSpecialContentAdmissionKey: EnvironmentKey {
    static let defaultValue = SpecialContentAdmission.standard
}

extension EnvironmentValues {
    var markdownSpecialContentAdmission: SpecialContentAdmission {
        get { self[MarkdownSpecialContentAdmissionKey.self] }
        set { self[MarkdownSpecialContentAdmissionKey.self] = newValue }
    }
}

extension View {
    /// NR10.5 R1: which typed sources the Markdown views below treat as
    /// special content (formulas, diagrams). The table is decided at
    /// preparation and is part of the prepared plan's identity; changing it
    /// prepares the document again. `.standard` is the default; `.none`
    /// keeps every fence as code and every formula as its readable source.
    /// Admission alone renders nothing: content of a kind renders only when
    /// an engine for that kind completes artwork.
    public func markdownSpecialContentAdmission(_ admission: SpecialContentAdmission) -> some View {
        environment(\.markdownSpecialContentAdmission, admission)
    }
}
