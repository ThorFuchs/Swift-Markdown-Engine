// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

/// Read-only native text projection. No parsing, style resolution, URL
/// admission, or resource loading. Roles distinguish authored text from
/// intentionally visible placeholders for capabilities not yet implemented.
package struct InlineDisplayRun: Sendable, Identifiable {
    package enum Role: Sendable, Equatable {
        case text, code, softBreak, hardBreak
        case imageFallback, mathInline, rawHTML, customFallback, footnoteFallback
    }

    package let id: PreparedNodeID
    package let sourceRange: MarkdownSourceRange?
    package let text: String
    package let role: Role
    package let traits: InlineTraits
    /// Exact semantic ancestry from the corresponding prepared leaf.
    package let semanticRolePath: [SemanticStyleContract.DocumentStyleRole]
    package let link: LinkReference?
    package let formula: PreparedFormula?
    package let image: PreparedImageReference?

    /// NR10.5 R1: a typed inline formula, when the admission names one.
    package func richSource(admission: SpecialContentAdmission) -> RichArtifactSource? {
        guard let formula, role == .mathInline,
              let kind = admission.kind(for: .typedInlineFormula) else { return nil }
        return .init(kind: kind, source: formula.literal)
    }

    package var isFallback: Bool {
        switch role {
        case .imageFallback, .mathInline, .rawHTML, .customFallback, .footnoteFallback: true
        case .text, .code, .softBreak, .hardBreak: false
        }
    }
}

/// Derived from one prepared inline sequence, using that document's actual
/// parser profile. Text is already interpreted by SwiftGFM, never parsed again.
package struct InlineTextProjection: Sendable {
    package let runs: [InlineDisplayRun]

    package var plainText: String { runs.map(\.text).joined() }

    package init(_ content: [PreparedInline], configuration: MarkdownConfiguration) {
        // The pinned HTML renderer gives hardBreaks precedence over noBreaks.
        // Default HTML soft breaks collapse to a space in normal text flow.
        let softBreak = configuration.options.contains(.hardBreaks) ? "\n" : " "
        self.runs = content.map { item in
            let role: InlineDisplayRun.Role
            let text: String
            var formula: PreparedFormula?
            var imageReference: PreparedImageReference?
            switch item.content {
            case .text(let value):
                role = .text
                text = value
            case .code(let value):
                role = .code
                text = value
            case .mathInline(let value):
                role = .mathInline
                text = value.fallback
                formula = value
            case .softBreak:
                role = .softBreak
                text = softBreak
            case .hardBreak:
                role = .hardBreak
                text = "\n"
            case .image(let image):
                role = .imageFallback
                let alt = Self.altText(image.alt)
                imageReference = .init(destination: image.destination, title: image.title, altText: alt)
                text = alt.isEmpty ? "[Image]" : "[Image: \(alt)]"
            case .opaque(.html(let value)):
                role = .rawHTML
                text = value
            case .opaque(.custom(let enter, let exit, let hasChildren)):
                role = .customFallback
                text = "[Unsupported inline content: " + enter + (hasChildren ? " … " : "") + exit + "]"
            case .footnoteReference(let literal):
                role = .footnoteFallback
                text = "[Footnote reference: \(literal)]"
            }
            return InlineDisplayRun(
                id: item.id, sourceRange: item.sourceRange, text: text,
                role: role, traits: item.traits, semanticRolePath: item.semanticRolePath,
                link: item.link, formula: formula, image: imageReference
            )
        }
    }

    private init(runs: [InlineDisplayRun]) { self.runs = runs }

    /// The first paragraph of a GitHub alert as readers see it: a strong
    /// title on its own line in place of the `[!NOTE]` marker. The title is
    /// English, as in the exported formats. Its runs keep the identities of
    /// the marker's runs.
    func titled(_ alert: MarkdownAlert.Kind, replacing count: Int) -> Self {
        guard count > 0, count <= runs.count else { return self }
        let marker = runs[0], end = runs[count - 1], rest = runs.dropFirst(count)
        var title = [InlineDisplayRun(id: marker.id, sourceRange: marker.sourceRange,
            text: alert.rawValue.prefix(1).uppercased() + alert.rawValue.dropFirst(), role: .text,
            traits: marker.traits.union(.strong), semanticRolePath: marker.semanticRolePath + [.strong],
            link: nil, formula: nil, image: nil)]
        if !rest.isEmpty, end.id != marker.id {
            title.append(InlineDisplayRun(id: end.id, sourceRange: end.sourceRange, text: "\n", role: .hardBreak,
                traits: end.traits, semanticRolePath: end.semanticRolePath, link: nil, formula: nil, image: nil))
        }
        return Self(runs: title + rest)
    }

    // The prepared IR is bounded by NR01. Alt text is a label, not a new
    // content view; nested images contribute their alt, never their URL.
    private static func altText(_ content: [PreparedInline]) -> String {
        var result = ""
        var pending = Array(content.reversed())
        while let item = pending.popLast() {
            switch item.content {
            case .text(let text), .code(let text):
                result += text
            case .mathInline(let value):
                result += value.fallback
            case .softBreak, .hardBreak:
                result += " "
            case .image(let image):
                pending.append(contentsOf: image.alt.reversed())
            case .opaque(.html(let text)):
                result += text
            case .opaque(.custom(let enter, let exit, let hasChildren)):
                result += enter + (hasChildren ? " … " : "") + exit
            case .footnoteReference(let literal):
                result += "[Footnote reference: \(literal)]"
            }
        }
        return result
    }
}
