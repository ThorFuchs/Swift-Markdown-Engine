// SPDX-License-Identifier: Apache-2.0
@_exported import MarkdownArtifacts
import MarkdownSemantics
import SwiftGFM
import SwiftMDTypst

/// Everything a build freezes before it starts.
public struct CompilationRequest: Sendable {
    /// The original source.
    public var source: SourceText
    /// The parse profile, chosen explicitly.
    public var profile: MarkdownParseProfile
    /// Semantic settings. ``SemanticOptions/publication`` reads leading
    /// YAML front matter as metadata; the default, ``SemanticOptions/standard``,
    /// matches `MarkdownSession`, so a session snapshot and a build agree.
    public var options: SemanticOptions
    /// Layout inputs for artwork.
    public var parameters: RenderParameters
    /// Further appearances to draw, such as `[.dark]` beside a light
    /// build. Only providers that depend on
    /// ``LayoutDependency/appearance`` render again; writers receive the
    /// results as appearance variants.
    public var alternateAppearances: [RenderAppearance]
    /// Artifact providers, tried in order for each kind.
    public var providers: [any ArtifactProvider]
    /// Math definitions in source order, nil to disable macros.
    public var mathContext: (any MathContextProvider)?
    /// Preferred artifact formats, most preferred first.
    public var preferredFormats: [String]
    /// Native Typst math, for example Swift Math Engine's TypstEngine via
    /// MarkdownEngineMath. Without it formulas are written as Typst raw TeX
    /// with a diagnostic.
    public var typstMath: TypstWriter.MathRenderer?
    /// Format conversions applied when writing, such as MathML to Office Math.
    public var converters: [ArtifactConverter]
    /// Publication policy.
    public var policy: PublicationPolicy
    /// Work bounds.
    public var budget: ResourceBudget
    /// Free-form build metadata, recorded in the manifest. `title`,
    /// `author` and `language` override the document's front matter.
    public var metadata: [String: String]
    /// Trusted CSS added to HTML and EPUB pages, such as
    /// `SwiftMathMLProvider.pageStylesheet` for the MathML it renders.
    public var stylesheets: [String]
    /// Typesets the Typst project as PDF for ``OutputTarget/pdf``, for
    /// example Swift-Typst via MarkdownEnginePDF. Without it the PDF target
    /// fails with ``PDFRenderingError/unavailable``.
    public var pdf: PDFRenderer?

    /// Creates a request.
    public init(
        source: SourceText, profile: MarkdownParseProfile = .viewMarkdownV1, options: SemanticOptions = .standard,
        parameters: RenderParameters = RenderParameters(), alternateAppearances: [RenderAppearance] = [],
        providers: [any ArtifactProvider] = [],
        mathContext: (any MathContextProvider)? = nil, typstMath: TypstWriter.MathRenderer? = nil,
        converters: [ArtifactConverter] = [], preferredFormats: [String] = ["application/mathml+xml", "image/svg+xml", "image/png"],
        policy: PublicationPolicy = .preview, budget: ResourceBudget = .unlimited, metadata: [String: String] = [:],
        stylesheets: [String] = [], pdf: PDFRenderer? = nil
    ) {
        self.source = source
        self.profile = profile
        self.options = options
        self.parameters = parameters
        self.alternateAppearances = alternateAppearances
        self.providers = providers
        self.mathContext = mathContext
        self.preferredFormats = preferredFormats
        self.typstMath = typstMath
        self.converters = converters
        self.policy = policy
        self.budget = budget
        self.metadata = metadata
        self.stylesheets = stylesheets
        self.pdf = pdf
    }
}

/// An immutable, complete build: snapshot, plan, every resolved artifact and
/// the provider versions that produced them. Writers read only this value.
public struct FrozenBuild: Sendable {
    /// The snapshot that was compiled.
    public let snapshot: DocumentSnapshot
    /// Publication policy.
    public let policy: PublicationPolicy
    /// Layout inputs.
    public let parameters: RenderParameters
    /// Every provider identity offered to the build.
    public let providers: [ProviderIdentity]
    /// Math context provider, if macros were enabled.
    public let mathContextProvider: ProviderIdentity?
    /// Recorded metadata.
    public let metadata: [String: String]
    /// Native Typst math renderer, frozen with the build.
    public let typstMath: TypstWriter.MathRenderer?
    /// Format conversions, frozen with the build.
    public let converters: [ArtifactConverter]
    /// PDF typesetter, frozen with the build.
    public let pdf: PDFRenderer?
    /// Extra page CSS, frozen with the build.
    public let stylesheets: [String]
    /// Counter values when the build was frozen.
    public let counters: [EngineCounters.Event: Int]

    /// Resolved artifacts and their binding.
    public let resolution: ArtifactResolution
    /// The artifact plan.
    public var plan: ArtifactPlan { resolution.plan }
    /// Plans for the alternate appearances.
    public var variants: [RenderAppearance: ArtifactPlan] { resolution.variants }
    /// Result of every plan entry.
    public var results: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] { resolution.results }

    /// The result bound to an occurrence.
    public func result(for occurrence: OccurrenceID) -> Result<RenderedArtifact, ArtifactFailure>? {
        resolution.result(for: occurrence)
    }

    /// Problems that block strict publication: missing, failed or degraded
    /// artifacts, each at its occurrence's location.
    public var blockingProblems: [EngineDiagnostic] { resolution.blockingProblems }

    /// Diagnostics of the snapshot followed by artifact problems.
    public var diagnostics: [EngineDiagnostic] {
        snapshot.diagnostics
            + blockingProblems.map {
                EngineDiagnostic(
                    code: $0.code, severity: policy == .strict ? .error : .warning, message: $0.message,
                    span: $0.span, occurrence: $0.occurrence)
            }
    }
}

/// The headless compiler: one parse, a frozen plan, every required artifact
/// resolved before anything is written.
public enum Compiler {
    /// Builds a request.
    ///
    /// - Parameters:
    ///   - request: The frozen inputs.
    ///   - counters: Receives parse, projection and render counts.
    /// - Throws: ``SnapshotError`` when the source cannot be read.
    public static func build(_ request: CompilationRequest, counters: EngineCounters = EngineCounters()) async throws(
        SnapshotError
    ) -> FrozenBuild {
        let snapshot = try DocumentSnapshot.read(
            request.source, revision: DocumentRevision(1), profile: request.profile, options: request.options,
            counters: counters)
        return await build(snapshot, request: request, counters: counters)
    }

    /// Builds an existing snapshot, for example one frozen by an
    /// interactive session. The snapshot is not parsed again.
    public static func build(
        _ snapshot: DocumentSnapshot, request: CompilationRequest, counters: EngineCounters = EngineCounters()
    ) async -> FrozenBuild {
        let resolution = await ArtifactResolver.resolve(
            snapshot, providers: request.providers, parameters: request.parameters,
            alternateAppearances: request.alternateAppearances, mathContext: request.mathContext,
            preferredFormats: request.preferredFormats, converters: request.converters, policy: request.policy,
            budget: request.budget, counters: counters)
        return FrozenBuild(
            snapshot: snapshot, policy: request.policy, parameters: request.parameters,
            providers: request.providers.map(\.identity), mathContextProvider: request.mathContext?.identity,
            metadata: request.metadata, typstMath: request.typstMath, converters: request.converters,
            pdf: request.pdf, stylesheets: request.stylesheets, counters: counters.snapshot, resolution: resolution)
    }
}
