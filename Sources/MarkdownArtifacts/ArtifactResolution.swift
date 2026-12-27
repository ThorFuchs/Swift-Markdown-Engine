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
        artifactStore(convertingTo: nil)
    }

    /// The same store for a writer that reads only some converted formats:
    /// conversions to any other format are not run. Rendered artifacts are
    /// always bound. Pass nil to run every conversion.
    ///
    /// A conversion that loses something is left out under strict
    /// publication. The diagnostics name every use of it, with the code
    /// `math-approximated` for formulas and `fidelity` for the rest;
    /// `conversion-note` marks a difference that loses no content.
    public func artifactStore(convertingTo formats: Set<String>?) -> (
        store: ArtifactStore, diagnostics: [EngineDiagnostic]
    ) {
        var store = ArtifactStore()
        var diagnostics: [EngineDiagnostic] = []
        var places = Places(snapshot)
        var artwork = Artwork(resolution: self, formats: formats)
        // The first use of each request, and whether another use needs a different artifact.
        var uses: [ArtifactRequest: (key: RenderKey, occurrence: OccurrenceID, isAmbiguous: Bool)] = [:]
        var unbound: [(Occurrence, ArtifactRequest)] = []
        for occurrence in snapshot.occurrences {
            guard let request = Self.request(for: occurrence), let key = plan.keys[occurrence.id] else { continue }
            if let first = uses[request] {
                if first.key != key { uses[request]!.isAmbiguous = true }
            } else {
                uses[request] = (key, occurrence.id, false)
            }
            let bound = artwork.all(for: occurrence.id, main: key)
            for remark in bound.remarks {
                let code = remark.isLoss ? (Self.isMath(occurrence.kind) ? "math-approximated" : "fidelity") : "conversion-note"
                diagnostics.append(
                    EngineDiagnostic(
                        code: code, severity: remark.isLoss && policy == .strict ? .error : .warning,
                        message: remark.message, span: occurrence.span, occurrence: occurrence.id))
            }
            guard let place = places.next(occurrence, request) else {
                unbound.append((occurrence, request))
                continue
            }
            for artifact in bound.artifacts { store.add(artifact, for: place) }
        }
        for (request, use) in uses where !use.isAmbiguous {
            for artifact in artwork.all(for: use.occurrence, main: use.key).artifacts { store.add(artifact, for: request) }
        }
        for (occurrence, request) in unbound where uses[request]?.isAmbiguous == true {
            diagnostics.append(
                EngineDiagnostic(
                    code: "occurrence-binding-ambiguous", severity: .error,
                    message: "\(occurrence.kind.name) needs a different artifact than an identical spelling "
                        + "elsewhere, and it lies in no positioned block to bind it to.",
                    span: occurrence.span, occurrence: occurrence.id))
        }
        return (store, diagnostics)
    }

    /// The macros in effect at each formula, in source order, by the place
    /// where a writer asks for it. Empty without a math context provider.
    package func mathContexts() -> [ArtifactOccurrence: [String: String]] {
        guard !plan.contexts.isEmpty else { return [:] }
        var places = Places(snapshot)
        var contexts: [ArtifactOccurrence: [String: String]] = [:]
        for occurrence in snapshot.occurrences {
            guard let request = Self.request(for: occurrence), plan.keys[occurrence.id] != nil,
                let place = places.next(occurrence, request), let context = plan.contexts[occurrence.id],
                !context.macros.isEmpty
            else { continue }
            contexts[place] = context.macros
        }
        return contexts
    }

    /// Finds where writers ask for each use, as they count while they walk
    /// the document. Every use must be passed once, in snapshot order.
    private struct Places {
        private let blocks: BlockIndex
        private var counts: [MarkdownByteRange: [ArtifactRequest: Int]] = [:]

        init(_ snapshot: DocumentSnapshot) { blocks = BlockIndex(snapshot) }

        /// Nil for a use that lies in no positioned block.
        mutating func next(_ occurrence: Occurrence, _ request: ArtifactRequest) -> ArtifactOccurrence? {
            guard let container = occurrence.span.flatMap(blocks.innermost) else { return nil }
            let ordinal = counts[container, default: [:]][request, default: 0]
            counts[container, default: [:]][request] = ordinal + 1
            return ArtifactOccurrence(request: request, block: container, ordinal: ordinal)
        }
    }

    /// The writer artifacts of each render key, converted once however often the key is used.
    private struct Artwork {
        typealias Remark = (message: String, isLoss: Bool)
        typealias Bound = (artifacts: [Artifact], remarks: [Remark])
        private struct Slot: Hashable {
            let key: RenderKey
            let appearance: ArtifactAppearance?
        }

        let resolution: ArtifactResolution
        let variants: [(appearance: ArtifactAppearance, plan: ArtifactPlan)]
        let converters: [ArtifactConverter]
        private var made: [Slot: Bound] = [:]

        init(resolution: ArtifactResolution, formats: Set<String>?) {
            self.resolution = resolution
            variants = resolution.variants.sorted { $0.key.rawValue < $1.key.rawValue }
                .map { ($0.key == .dark ? .dark : .light, $0.value) }
            converters = resolution.converters.filter { formats?.contains($0.to) ?? true }
        }

        /// The artifacts of one use: the main plan's, then the appearance
        /// variants whose key differs from it, marked with their appearance.
        mutating func all(for occurrence: OccurrenceID, main: RenderKey) -> Bound {
            var result = artifacts(for: main, in: resolution.plan, appearance: nil)
            for variant in variants {
                guard let key = variant.plan.keys[occurrence], key != main else { continue }
                let more = artifacts(for: key, in: variant.plan, appearance: variant.appearance)
                result.artifacts += more.artifacts
                result.remarks += more.remarks
            }
            return result
        }

        /// The result for one render key and its conversions.
        private mutating func artifacts(for key: RenderKey, in plan: ArtifactPlan, appearance: ArtifactAppearance?) -> Bound {
            let slot = Slot(key: key, appearance: appearance)
            if let bound = made[slot] { return bound }
            let bound = make(key, in: plan, appearance: appearance)
            made[slot] = bound
            return bound
        }

        private func make(_ key: RenderKey, in plan: ArtifactPlan, appearance: ArtifactAppearance?) -> Bound {
            let isStrict = resolution.policy == .strict
            guard case .success(let artifact)? = resolution.results[key] else { return ([], []) }
            if case .degraded = artifact.fidelity, isStrict { return ([], []) }
            let size = artifact.size.map { ArtifactSize(width: $0.width, height: $0.height) }
            func written(_ data: [UInt8], _ format: String) -> Artifact {
                Artifact(
                    data: Data(data), format: Artifact.Format(rawValue: format), size: size,
                    baseline: artifact.baseline, appearance: appearance)
            }
            var artifacts = [written(artifact.data, artifact.format)]
            var remarks: [Remark] = []
            // A conversion is the same picture or formula in another format, so
            // it keeps the frame and baseline: a raster made from a vector
            // drawing at twice its size is still placed at the drawing's size.
            for converter in converters where converter.from == artifact.format {
                guard let job = plan.entry(key)?.job, let converted = converter.convert(artifact, of: job) else { continue }
                if case .degraded(let reason) = converted.fidelity {
                    remarks.append((reason, true))
                    if isStrict { continue }
                }
                remarks += converted.notes.map { ($0, false) }
                artifacts.append(written(converted.data, converter.to))
            }
            return (artifacts, remarks)
        }
    }

    /// Finds the innermost semantic block around a use. Blocks nest or lie
    /// apart, so the last block that starts at or before a position and the
    /// blocks around it are the only candidates.
    private struct BlockIndex {
        /// Parser range (what writers see), original range (what occurrences
        /// use) and the block around it.
        private var blocks: [(parser: MarkdownByteRange, original: Range<Int>, parent: Int?)] = []

        /// Every semantic block with a position, footnotes included.
        init(_ snapshot: DocumentSnapshot) {
            var found: [(parser: MarkdownByteRange, original: Range<Int>)] = []
            func visit(_ blocks: [SemanticBlock]) {
                for block in blocks {
                    if let range = block.byteRange {
                        found.append(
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
            // Outer before inner. Of two equal ranges the one visited first counts as the inner one.
            let order = found.indices.sorted { lhs, rhs in
                let (left, right) = (found[lhs].original, found[rhs].original)
                if left.lowerBound != right.lowerBound { return left.lowerBound < right.lowerBound }
                if left.upperBound != right.upperBound { return left.upperBound > right.upperBound }
                return lhs > rhs
            }
            for index in order {
                let block = found[index]
                var parent = blocks.indices.last
                while let candidate = parent, blocks[candidate].original.upperBound < block.original.upperBound {
                    parent = blocks[candidate].parent
                }
                blocks.append((block.parser, block.original, parent))
            }
        }

        func innermost(_ span: Range<Int>) -> MarkdownByteRange? {
            var low = 0
            var high = blocks.count
            while low < high {
                let middle = (low + high) / 2
                if blocks[middle].original.lowerBound <= span.lowerBound { low = middle + 1 } else { high = middle }
            }
            var candidate = low > 0 ? low - 1 : nil
            while let index = candidate, blocks[index].original.upperBound < span.upperBound {
                candidate = blocks[index].parent
            }
            return candidate.map { blocks[$0].parser }
        }
    }

    private static func isMath(_ kind: Occurrence.Kind) -> Bool { kind == .inlineMath || kind == .displayMath }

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
