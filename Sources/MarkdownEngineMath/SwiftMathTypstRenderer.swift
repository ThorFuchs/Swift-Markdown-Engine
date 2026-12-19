// SPDX-License-Identifier: Apache-2.0
import SwiftMDTypst

#if canImport(SwiftMathTypst)
import SwiftMathTypst

/// Native Typst math from Swift Math Engine's `TypstEngine`, for
/// `CompilationRequest/typstMath`. Approximations are reported as inexact
/// with the engine's notes; definitions flow to later formulas.
public enum SwiftMathTypstRenderer {
    /// The Typst version the engine targets; the project must compile with it.
    public static var typstVersion: String { TypstEngine.typstVersion }

    /// A renderer for `TypstWriter(math:)`.
    public static func renderer(globalGroup: Bool = false) -> TypstWriter.MathRenderer {
        { request in
            let options = RenderOptions(macros: request.macros, throwOnError: true, globalGroup: globalGroup)
            let document = try TypstEngine().render(
                request.tex, mode: request.display ? .display : .inline, options: options, policy: .approximate)
            return TypstMath(
                body: document.body, tag: document.tag, isExact: document.fidelity == .exact,
                notes: document.diagnostics.map { String(describing: $0) }, macros: document.macros)
        }
    }
}
#endif
