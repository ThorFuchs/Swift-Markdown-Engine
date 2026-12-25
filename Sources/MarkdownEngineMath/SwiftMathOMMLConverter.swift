// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics

#if canImport(SwiftMathOMML)
import SwiftMathOMML

/// Office Math (`<m:oMath>`) from Swift Math Engine's `OMMLEngine`: native,
/// editable Word equations written from the TeX itself.
///
/// The formula is read with the definitions in effect at its place, as the
/// MathML provider reads it. What Office Math cannot show, such as the rules
/// of an array, is reported: strict publication leaves the equation out and
/// fails, a preview writes the approximation. Spacing and sizes that Office
/// Math chooses itself are only noted. ``MathMLToOMML`` remains for formulas that
/// exist only as MathML.
public enum SwiftMathOMMLConverter {
    /// The converter for `CompilationRequest/converters`.
    ///
    /// - Parameter globalGroup: The same value as the ``SwiftMathMLProvider`` of the build.
    public static func converter(globalGroup: Bool = false) -> ArtifactConverter {
        ArtifactConverter(
            from: "application/mathml+xml", to: "application/omml+xml",
            identity: ProviderIdentity(name: "SwiftMathOMML", version: swiftMathEngineVersion + (globalGroup ? "+global" : ""))
        ) { _, job in
            let options = RenderOptions(macros: job.context.macros, throwOnError: true, globalGroup: globalGroup)
            guard
                let document = try? OMMLEngine().render(
                    job.input, mode: job.kind == .displayMath ? .display : .inline, options: options,
                    policy: .approximate)
            else { return nil }
            var markup = document.oMath
            if let tag = document.tag {
                // The equation number is not part of the equation; it follows it in the same line.
                let end = "</m:oMath>"
                let number = MathMLToOMML.run("\u{2003}\u{2003}" + tag, style: nil, normalText: true)
                markup = String(markup.dropLast(end.count)) + number + end
            }
            var losses: [String] = []
            var notes: [String] = []
            // A `note` tells how something exact was written, such as the number of the equation.
            for diagnostic in document.diagnostics where diagnostic.severity != .note {
                if let feature = diagnostic.featureID, layoutFeatures.contains(feature) {
                    if !notes.contains(diagnostic.message) { notes.append(diagnostic.message) }
                } else if !losses.contains(diagnostic.message) {
                    losses.append(diagnostic.message)
                }
            }
            // An approximation without a reason still counts as a loss.
            if document.fidelity != .exact, losses.isEmpty, notes.isEmpty { losses = ["The equation is approximated."] }
            return ArtifactConversion(
                data: Array(markup.utf8), fidelity: losses.isEmpty ? .exact : .degraded(losses.joined(separator: " ")),
                notes: notes)
        }
    }

    /// Approximations of `OMMLEngine` that change only spacing or size: the
    /// Office math engine sets both by itself.
    static let layoutFeatures: Set<String> = [
        "omml.class", "omml.delimiter.size", "omml.fraction.thickness", "omml.space", "omml.space.negative", "omml.style",
        "omml.table.rowDistance", "omml.table.small", "omml.table.stretch",
    ]
}
#endif
