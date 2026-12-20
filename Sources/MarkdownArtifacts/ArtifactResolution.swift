// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import SwiftGFM
import SwiftMD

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

/// Every artifact of one snapshot, resolved before anything is written,
/// and its binding to the Swift-MD writers. It needs no writer, compiler
/// or publisher, so a host such as a Quick Look extension can resolve and
/// bind artwork for its own writer.
public struct ArtifactResolution: Sendable {
    /// The snapshot whose occurrences were planned.
    public let snapshot: DocumentSnapshot
    /// The artifact plan.
    public let plan: ArtifactPlan
    /// Plans for the alternate appearances. Their keys equal the main
    /// plan's wherever a provider does not depend on appearance.
    public let variants: [RenderAppearance: ArtifactPlan]
    /// Result of every plan entry.
    public let results: [RenderKey: Result<RenderedArtifact, ArtifactFailure>]
    /// Publication policy: strict drops degraded results from the store.
    public let policy: PublicationPolicy
    /// Format conversions applied when binding, such as PDF to PNG.
    public let converters: [ArtifactConverter]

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

    /// The resolved artifacts as the Swift-MD writers read them, bound to
    /// each occurrence, and diagnostics for occurrences that cannot be bound.
    ///
    /// Every artifact is bound to its occurrence: the innermost semantic
    /// block containing it and its position among equal requests there, which
    /// is how writers count while they walk the document. Two uses with the
    /// same spelling but different render keys, such as `\v+1` under two
    /// macro contexts, therefore keep their own artwork. A request is also
    /// bound as a whole only when all its uses share one render key, so a
    /// lookup without an occurrence never gets another use's artwork. An
    /// occurrence that lies in no positioned block and needs a different
    /// artifact than an equal spelling is reported and left to the writer's
    /// fallback.
    public func artifactStore() -> (store: ArtifactStore, diagnostics: [EngineDiagnostic]) {
        var store = ArtifactStore()
        var diagnostics: [EngineDiagnostic] = []
        let blocks = positionedBlocks()
        var keysByRequest: [ArtifactRequest: Set<RenderKey>] = [:]
        var firstKey: [ArtifactRequest: RenderKey] = [:]
        var counts: [MarkdownByteRange: [ArtifactRequest: Int]] = [:]
        var unbound: [(Occurrence, ArtifactRequest)] = []
        for occurrence in snapshot.occurrences {
            guard let request = Self.request(for: occurrence), let key = plan.keys[occurrence.id] else { continue }
            keysByRequest[request, default: []].insert(key)
            if firstKey[request] == nil { firstKey[request] = key }
            // The innermost block: the shortest range that contains the occurrence.
            let container = occurrence.span.flatMap { span in
                blocks.filter { $0.original.lowerBound <= span.lowerBound && span.upperBound <= $0.original.upperBound }
                    .min { $0.original.count < $1.original.count }
            }
            guard let container else {
                unbound.append((occurrence, request))
                continue
            }
            let ordinal = counts[container.parser, default: [:]][request, default: 0]
            counts[container.parser, default: [:]][request] = ordinal + 1
            let place = ArtifactOccurrence(request: request, block: container.parser, ordinal: ordinal)
            for artifact in artifacts(for: key) + variantArtifacts(for: occurrence.id, main: key) {
                store.add(artifact, for: place)
            }
        }
        for (request, keys) in keysByRequest where keys.count == 1 {
            for artifact in artifacts(for: keys.first!) { store.add(artifact, for: request) }
            if let occurrence = snapshot.occurrences.first(where: { plan.keys[$0.id] == keys.first! }) {
                for artifact in variantArtifacts(for: occurrence.id, main: keys.first!) {
                    store.add(artifact, for: request)
                }
            }
        }
        for (occurrence, request) in unbound where (keysByRequest[request]?.count ?? 0) > 1 {
            diagnostics.append(
                EngineDiagnostic(
                    code: "occurrence-binding-ambiguous", severity: .error,
                    message: "\(occurrence.kind.name) needs a different artifact than an identical spelling "
                        + "elsewhere, and it lies in no positioned block to bind it to.",
                    span: occurrence.span, occurrence: occurrence.id))
        }
        return (store, diagnostics)
    }

    /// The appearance variants of one occurrence whose key differs from
    /// the main plan's, marked with their appearance.
    private func variantArtifacts(for occurrence: OccurrenceID, main: RenderKey) -> [Artifact] {
        variants.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { appearance, variant -> [Artifact] in
            guard let key = variant.keys[occurrence], key != main else { return [] }
            return artifacts(for: key, appearance: appearance == .dark ? .dark : .light)
        }
    }

    /// The writer artifacts for one render key: the result and its conversions.
    private func artifacts(for key: RenderKey, appearance: ArtifactAppearance? = nil) -> [Artifact] {
        guard case .success(let artifact)? = results[key] else { return [] }
        if case .degraded = artifact.fidelity, policy == .strict { return [] }
        let size = artifact.size.map { ArtifactSize(width: $0.width, height: $0.height) }
        var result = [
            Artifact(
                data: Data(artifact.data), format: Artifact.Format(rawValue: artifact.format),
                size: size, baseline: artifact.baseline, appearance: appearance)
        ]
        // A conversion is the same picture or formula in another format, so
        // it keeps the frame and baseline: a raster made from a vector
        // drawing at twice its size is still placed at the drawing's size.
        for converter in converters where converter.from == artifact.format {
            if let converted = converter.convert(artifact.data) {
                result.append(
                    Artifact(
                        data: Data(converted), format: Artifact.Format(rawValue: converter.to), size: size,
                        baseline: artifact.baseline, appearance: appearance))
            }
        }
        return result
    }

    /// Every semantic block with a position, footnotes included, with its
    /// parser range (what writers see) and its original range (what
    /// occurrences use).
    private func positionedBlocks() -> [(parser: MarkdownByteRange, original: Range<Int>)] {
        var result: [(parser: MarkdownByteRange, original: Range<Int>)] = []
        func visit(_ blocks: [SemanticBlock]) {
            for block in blocks {
                if let range = block.byteRange {
                    result.append(
                        (range, snapshot.source.originalRange(ofParserRange: range.lowerBound..<range.upperBound)))
                }
                switch block.content {
                case .quote(let children), .alert(_, let children): visit(children)
                case .list(_, _, let items): for item in items { visit(item.blocks) }
                default: break
                }
            }
        }
        visit(snapshot.semantic.blocks)
        for footnote in snapshot.semantic.footnotes { visit(footnote.blocks) }
        return result
    }

    static func request(for occurrence: Occurrence) -> ArtifactRequest? {
        switch occurrence.kind {
        case .inlineMath: .math(tex: occurrence.payload, display: false)
        case .displayMath: .math(tex: occurrence.payload, display: true)
        case .diagram(let language): .diagram(language: language, source: occurrence.payload)
        case .image: .image(destination: occurrence.payload)
        default: nil
        }
    }

}

/// Resolves the artifacts of a snapshot with providers, within a budget.
public enum ArtifactResolver {
    /// Plans every rich occurrence and renders each distinct key once.
    ///
    /// - Parameters:
    ///   - snapshot: The snapshot to plan; it is not parsed again.
    ///   - providers: Tried in order for each kind.
    ///   - parameters: Layout inputs.
    ///   - alternateAppearances: Further appearances; only providers that
    ///     depend on appearance render again.
    ///   - mathContext: Math definitions in source order, nil to disable macros.
    ///   - preferredFormats: Most preferred first.
    ///   - converters: Conversions applied when binding.
    ///   - policy: Publication policy.
    ///   - budget: Work bounds.
    ///   - counters: Receives render counts.
    ///   - reusing: Results of an earlier resolution of the same publication,
    ///     by render key. A successful result whose key this plan also needs
    ///     is reused instead of rendered (counted as `renderCacheHit`); its
    ///     bytes still count against the budget. Equal keys mean equal
    ///     effective inputs: kind, input, context, format, provider version and
    ///     the layout parameters the provider depends on.
    public static func resolve(
        _ snapshot: DocumentSnapshot, providers: [any ArtifactProvider], parameters: RenderParameters = RenderParameters(),
        alternateAppearances: [RenderAppearance] = [], mathContext: (any MathContextProvider)? = nil,
        preferredFormats: [String] = ["application/mathml+xml", "image/svg+xml", "image/png"],
        converters: [ArtifactConverter] = [], policy: PublicationPolicy = .preview, budget: ResourceBudget = .unlimited,
        counters: EngineCounters = EngineCounters(),
        reusing: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] = [:]
    ) async -> ArtifactResolution {
        let plan = ArtifactPlan.make(
            snapshot, providers: providers, parameters: parameters, mathContext: mathContext,
            preferredFormats: preferredFormats)
        var variants: [RenderAppearance: ArtifactPlan] = [:]
        for appearance in alternateAppearances where appearance != parameters.appearance {
            variants[appearance] = ArtifactPlan.make(
                snapshot, providers: providers, parameters: parameters.with(appearance: appearance),
                mathContext: mathContext, preferredFormats: preferredFormats)
        }
        let jobs =
            plan.entries.map(\.job)
            + alternateAppearances.compactMap { variants[$0] }.flatMap { $0.entries.map(\.job) }
        var results: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] = [:]
        var renders = 0
        var bytes = 0
        for job in jobs where results[job.key] == nil {
            let key = job.key
            if Task.isCancelled {
                results[key] = .failure(.cancelled)
                continue
            }
            if case .success(let artifact)? = reusing[key] {
                counters.record(.renderCacheHit)
                if let maximum = budget.maximumBytesPerArtifact, artifact.data.count > maximum {
                    results[key] = .failure(
                        .budgetExhausted("Artifact of \(artifact.data.count) bytes exceeds the limit of \(maximum) per artifact."))
                } else if let maximum = budget.maximumArtifactBytes, bytes + artifact.data.count > maximum {
                    results[key] = .failure(.budgetExhausted("Artifact budget of \(maximum) bytes reached."))
                } else {
                    bytes += artifact.data.count
                    results[key] = .success(artifact)
                }
                continue
            }
            guard let provider = providers.first(where: { $0.accepts(job.kind) }) else {
                results[key] = .failure(.missingCapability("No provider renders \(job.kind.name)."))
                continue
            }
            if let maximum = budget.maximumRenders, renders >= maximum {
                results[key] = .failure(.budgetExhausted("Render budget of \(maximum) reached."))
                continue
            }
            renders += 1
            counters.record(.render)
            do throws(ArtifactFailure) {
                let artifact = try await provider.render(job)
                if let maximum = budget.maximumBytesPerArtifact, artifact.data.count > maximum {
                    results[key] = .failure(
                        .budgetExhausted("Artifact of \(artifact.data.count) bytes exceeds the limit of \(maximum) per artifact."))
                } else if let maximum = budget.maximumArtifactBytes, bytes + artifact.data.count > maximum {
                    results[key] = .failure(.budgetExhausted("Artifact budget of \(maximum) bytes reached."))
                } else {
                    bytes += artifact.data.count
                    results[key] = .success(artifact)
                }
            } catch {
                results[key] = .failure(error)
            }
        }
        return ArtifactResolution(
            snapshot: snapshot, plan: plan, variants: variants, results: results, policy: policy,
            converters: converters)
    }
}
