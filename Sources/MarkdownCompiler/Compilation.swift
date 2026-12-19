// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics
import SwiftGFM
import SwiftMDTypst

/// Whether a build may publish with missing or degraded artifacts.
public enum PublicationPolicy: String, Sendable, Hashable {
    /// Every rich occurrence needs an exact artifact; otherwise nothing is published.
    case strict
    /// Missing artifacts fall back to source with diagnostics.
    case preview
}

/// Bounds on the work of one build.
public struct ResourceBudget: Sendable, Hashable {
    /// Most provider calls, nil for no bound.
    public var maximumRenders: Int?
    /// Most artifact bytes in total, nil for no bound.
    public var maximumArtifactBytes: Int?
    /// Most bytes of any one artifact, nil for no bound. A larger artifact
    /// fails on its own and does not count toward the total.
    public var maximumBytesPerArtifact: Int?

    /// Creates a budget.
    public init(maximumRenders: Int? = nil, maximumArtifactBytes: Int? = nil, maximumBytesPerArtifact: Int? = nil) {
        self.maximumRenders = maximumRenders
        self.maximumArtifactBytes = maximumArtifactBytes
        self.maximumBytesPerArtifact = maximumBytesPerArtifact
    }

    /// No bounds.
    public static let unlimited = ResourceBudget()
}

/// Host-admitted image bytes by Markdown destination. The engine never
/// fetches or reads files itself.
public struct MediaCatalog: ArtifactProvider {
    /// One admitted image.
    public struct Item: Sendable, Hashable {
        /// The bytes.
        public let data: [UInt8]
        /// Media type, such as `image/png`.
        public let format: String
        /// Creates an item.
        public init(data: [UInt8], format: String) {
            self.data = data
            self.format = format
        }
    }

    private let items: [String: Item]

    /// Creates a catalog.
    public init(_ items: [String: Item] = [:]) { self.items = items }

    public var identity: ProviderIdentity {
        let digest = ContentDigest.sha256Hex(
            fields: items.keys.sorted().flatMap { [$0, ContentDigest.sha256Hex(items[$0]!.data)] })
        return ProviderIdentity(name: "MediaCatalog", version: String(digest.prefix(16)))
    }
    public var formats: [String] { ["image/png", "image/jpeg", "image/svg+xml"] }
    public var layoutDependencies: Set<LayoutDependency> { [] }
    public func accepts(_ kind: Occurrence.Kind) -> Bool { kind == .image }

    public func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        guard let item = items[job.input] else {
            throw .missingCapability("No admitted media for \(job.input).")
        }
        return RenderedArtifact(data: item.data, format: item.format, provider: identity)
    }
}

/// Everything a build freezes before it starts.
public struct CompilationRequest: Sendable {
    /// The original source.
    public var source: SourceText
    /// The parse profile, chosen explicitly.
    public var profile: MarkdownParseProfile
    /// Semantic settings.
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
    /// Free-form build metadata, recorded in the manifest.
    public var metadata: [String: String]

    /// Creates a request.
    public init(
        source: SourceText, profile: MarkdownParseProfile = .viewMarkdownV1, options: SemanticOptions = .standard,
        parameters: RenderParameters = RenderParameters(), alternateAppearances: [RenderAppearance] = [],
        providers: [any ArtifactProvider] = [],
        mathContext: (any MathContextProvider)? = nil, typstMath: TypstWriter.MathRenderer? = nil,
        converters: [ArtifactConverter] = [], preferredFormats: [String] = ["application/mathml+xml", "image/svg+xml", "image/png"],
        policy: PublicationPolicy = .preview, budget: ResourceBudget = .unlimited, metadata: [String: String] = [:]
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
    }
}

/// An immutable, complete build: snapshot, plan, every resolved artifact and
/// the provider versions that produced them. Writers read only this value.
public struct FrozenBuild: Sendable {
    /// The snapshot that was compiled.
    public let snapshot: DocumentSnapshot
    /// The artifact plan.
    public let plan: ArtifactPlan
    /// Plans for the alternate appearances. Their keys equal the main
    /// plan's wherever a provider does not depend on appearance.
    public let variants: [RenderAppearance: ArtifactPlan]
    /// Result of every plan entry.
    public let results: [RenderKey: Result<RenderedArtifact, ArtifactFailure>]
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
    /// Counter values when the build was frozen.
    public let counters: [EngineCounters.Event: Int]

    /// The result bound to an occurrence.
    public func result(for occurrence: OccurrenceID) -> Result<RenderedArtifact, ArtifactFailure>? {
        plan.keys[occurrence].flatMap { results[$0] }
    }

    /// Problems that block strict publication: missing, failed or degraded
    /// artifacts, each at its occurrence's location.
    public var blockingProblems: [EngineDiagnostic] {
        var problems: [EngineDiagnostic] = []
        for occurrence in snapshot.occurrences where occurrence.kind.isRich {
            let location = occurrence.span
            switch result(for: occurrence.id) {
            case .none:
                problems.append(
                    EngineDiagnostic(
                        code: "missing-capability", severity: .error,
                        message: "\(occurrence.kind.name) was not planned.", span: location,
                        occurrence: occurrence.id))
            case .failure(let failure)?:
                problems.append(
                    EngineDiagnostic(
                        code: failure.category, severity: .error, message: failure.description, span: location,
                        occurrence: occurrence.id))
            case .success(let artifact)?:
                if case .degraded(let reason) = artifact.fidelity {
                    problems.append(
                        EngineDiagnostic(
                            code: "fidelity", severity: .error, message: reason, span: location,
                            occurrence: occurrence.id))
                }
            }
        }
        for (appearance, variant) in variants.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for occurrence in snapshot.occurrences where occurrence.kind.isRich {
                guard let key = variant.keys[occurrence.id], key != plan.keys[occurrence.id],
                    case .failure(let failure)? = results[key]
                else { continue }
                problems.append(
                    EngineDiagnostic(
                        code: failure.category, severity: .error,
                        message: "\(appearance.rawValue) variant: \(failure.description)", span: occurrence.span,
                        occurrence: occurrence.id))
            }
        }
        return problems
    }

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
        let plan = ArtifactPlan.make(
            snapshot, providers: request.providers, parameters: request.parameters, mathContext: request.mathContext,
            preferredFormats: request.preferredFormats)
        var variants: [RenderAppearance: ArtifactPlan] = [:]
        for appearance in request.alternateAppearances where appearance != request.parameters.appearance {
            variants[appearance] = ArtifactPlan.make(
                snapshot, providers: request.providers, parameters: request.parameters.with(appearance: appearance),
                mathContext: request.mathContext, preferredFormats: request.preferredFormats)
        }
        let jobs =
            plan.entries.map(\.job)
            + request.alternateAppearances.compactMap { variants[$0] }.flatMap { $0.entries.map(\.job) }
        var results: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] = [:]
        var renders = 0
        var bytes = 0
        for job in jobs where results[job.key] == nil {
            let key = job.key
            if Task.isCancelled {
                results[key] = .failure(.cancelled)
                continue
            }
            guard let provider = request.providers.first(where: { $0.accepts(job.kind) }) else {
                results[key] = .failure(.missingCapability("No provider renders \(job.kind.name)."))
                continue
            }
            if let maximum = request.budget.maximumRenders, renders >= maximum {
                results[key] = .failure(.budgetExhausted("Render budget of \(maximum) reached."))
                continue
            }
            renders += 1
            counters.record(.render)
            do throws(ArtifactFailure) {
                let artifact = try await provider.render(job)
                if let maximum = request.budget.maximumBytesPerArtifact, artifact.data.count > maximum {
                    results[key] = .failure(
                        .budgetExhausted("Artifact of \(artifact.data.count) bytes exceeds the limit of \(maximum) per artifact."))
                } else if let maximum = request.budget.maximumArtifactBytes, bytes + artifact.data.count > maximum {
                    results[key] = .failure(.budgetExhausted("Artifact budget of \(maximum) bytes reached."))
                } else {
                    bytes += artifact.data.count
                    results[key] = .success(artifact)
                }
            } catch {
                results[key] = .failure(error)
            }
        }
        return FrozenBuild(
            snapshot: snapshot, plan: plan, variants: variants, results: results, policy: request.policy, parameters: request.parameters,
            providers: request.providers.map(\.identity), mathContextProvider: request.mathContext?.identity,
            metadata: request.metadata, typstMath: request.typstMath, converters: request.converters, counters: counters.snapshot)
    }
}
