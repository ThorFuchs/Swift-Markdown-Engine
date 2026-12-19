// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics

#if canImport(SwiftMathML)
import SwiftMathML

/// The Swift-Math-Engine release this package resolves; part of every math
/// render key. `PackageResolutionTests` checks it against Package.resolved.
public let swiftMathEngineVersion = "1.0.1"

/// Presentation MathML from Swift Math Engine's portable `MathMLEngine`, a
/// real provider on every platform.
///
/// Formulas render with the definitions established in source order
/// (`ArtifactJob/context`). A formula that does not compile is a
/// ``ArtifactFailure/representation(_:)`` failure; the engine's error
/// markup is never passed off as a rendering.
public struct SwiftMathMLProvider: ArtifactProvider, MathContextProvider {
    /// Whether every definition outside a group is global, as KaTeX's `globalGroup`.
    public let globalGroup: Bool

    /// Creates a provider.
    public init(globalGroup: Bool = false) { self.globalGroup = globalGroup }

    public var identity: ProviderIdentity {
        ProviderIdentity(name: "SwiftMathML", version: swiftMathEngineVersion + (globalGroup ? "+global" : ""))
    }
    public var formats: [String] { ["application/mathml+xml"] }
    public var layoutDependencies: Set<LayoutDependency> { [] }

    public func accepts(_ kind: Occurrence.Kind) -> Bool {
        kind == .inlineMath || kind == .displayMath
    }

    public func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        if Task.isCancelled { throw .cancelled }
        let mode: MathMode = job.kind == .displayMath ? .display : .inline
        let options = RenderOptions(macros: job.context.macros, throwOnError: true, globalGroup: globalGroup)
        do {
            let document = try MathMLEngine().render(job.input, mode: mode, options: options)
            return RenderedArtifact(data: Array(document.markup.utf8), format: "application/mathml+xml", provider: identity)
        } catch let failure as FormulaFailure {
            switch failure.stage {
            case .cancelled: throw .cancelled
            case .source, .export: throw .representation(failure.message)
            default: throw .representation("\(failure.stage.rawValue): \(failure.message)")
            }
        } catch {
            throw .representation(String(describing: error))
        }
    }

    // MARK: MathContextProvider

    public func mayDefine(_ tex: String) -> Bool {
        let markers = ["\\def", "\\gdef", "\\edef", "\\xdef", "\\global", "\\let", "\\newcommand", "\\renewcommand",
                       "\\providecommand"]
        return markers.contains { tex.contains($0) }
    }

    public func definitions(after tex: String, display: Bool, in context: MathContext) -> MathContext {
        let options = RenderOptions(macros: context.macros, throwOnError: false, globalGroup: globalGroup)
        guard let document = try? MathMLEngine().render(tex, mode: display ? .display : .inline, options: options)
        else { return context }
        return MathContext(macros: document.macros)
    }
}
#endif
