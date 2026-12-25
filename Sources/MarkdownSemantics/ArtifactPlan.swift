// SPDX-License-Identifier: Apache-2.0

/// Who produced an artifact. Test doubles say so, and every result carries
/// its provider, so evidence never confuses a double with a real engine.
public struct ProviderIdentity: Sendable, Hashable, CustomStringConvertible {
    /// Provider name, such as `SwiftMathML`.
    public let name: String
    /// Provider version that keys reusable work.
    public let version: String
    /// Whether this is a deterministic test double, not a real engine.
    public let isTestDouble: Bool

    /// Creates an identity.
    public init(name: String, version: String, isTestDouble: Bool = false) {
        self.name = name
        self.version = version
        self.isTestDouble = isTestDouble
    }

    public var description: String { "\(name)@\(version)" + (isTestDouble ? " (test double)" : "") }
}

/// Layout inputs an artifact may depend on.
public enum LayoutDependency: String, Sendable, Hashable, CaseIterable {
    case width, scale, theme, fonts, appearance
}

/// Light or dark presentation. A provider that lists
/// ``LayoutDependency/appearance`` draws a distinct artifact for each.
public enum RenderAppearance: String, Sendable, Hashable, CaseIterable {
    case light, dark
}

/// Presentation inputs of a render. Which of them enter a key depends on
/// the provider's ``ArtifactProvider/layoutDependencies``.
public struct RenderParameters: Sendable, Hashable {
    /// Available width in points, nil for unconstrained.
    public var width: Double?
    /// Device scale.
    public var scale: Double
    /// Identity of the resolved theme.
    public var themeIdentity: String
    /// Digest of the fonts in use.
    public var fontsDigest: String
    /// Light or dark presentation.
    public var appearance: RenderAppearance

    /// Creates parameters.
    public init(
        width: Double? = nil, scale: Double = 1, themeIdentity: String = "default", fontsDigest: String = "none",
        appearance: RenderAppearance = .light
    ) {
        self.width = width
        self.scale = scale
        self.themeIdentity = themeIdentity
        self.fontsDigest = fontsDigest
        self.appearance = appearance
    }

    /// The same parameters in another appearance.
    public func with(appearance: RenderAppearance) -> RenderParameters {
        var copy = self
        copy.appearance = appearance
        return copy
    }
}

/// The math definitions in effect at one formula, established in source order.
public struct MathContext: Sendable, Hashable {
    /// Macro name, such as `\v`, to replacement text.
    public let macros: [String: String]
    /// Creates a context.
    public init(macros: [String: String] = [:]) { self.macros = macros }
    /// An empty context.
    public static let empty = MathContext()
    /// Stable digest of the definitions.
    public var digest: String {
        macros.isEmpty
            ? "empty" : ContentDigest.sha256Hex(fields: macros.keys.sorted().flatMap { [$0, macros[$0]!] })
    }
}

/// Reusable-work identity (ADR 0001, invariant 2): effective input, mode,
/// context, provider version and requested output, plus the layout inputs
/// the provider declares relevant.
public struct RenderKey: Sendable, Hashable, CustomStringConvertible {
    /// Occurrence kind name, such as `math.inline`.
    public let kind: String
    /// Digest of the effective input.
    public let inputDigest: String
    /// Digest of the math context, `empty` when none.
    public let contextDigest: String
    /// The provider, nil when no provider accepts the kind.
    public let provider: ProviderIdentity?
    /// Requested media type.
    public let format: String
    /// The relevant layout inputs, in a stable spelling.
    public let layout: String

    public var description: String {
        let input = inputDigest.prefix(12)
        let context = contextDigest.prefix(12)
        return "\(kind)|\(input)|ctx:\(context)|\(provider?.description ?? "none")|\(format)|\(layout)"
    }
}

/// A rendered artifact.
public struct RenderedArtifact: Sendable, Hashable {
    /// How faithful the artifact is.
    public enum Fidelity: Sendable, Hashable {
        /// Represents the source completely.
        case exact
        /// Represents it with a stated loss.
        case degraded(String)
    }
    /// The bytes.
    public let data: [UInt8]
    /// Media type, such as `application/mathml+xml`.
    public let format: String
    /// Intrinsic size in points, if known.
    public let size: (width: Double, height: Double)?
    /// Distance from the bottom edge up to the baseline, for inline math.
    public let baseline: Double?
    /// Fidelity.
    public let fidelity: Fidelity
    /// The provider that produced it.
    public let provider: ProviderIdentity

    /// Creates an artifact.
    public init(
        data: [UInt8], format: String, size: (width: Double, height: Double)? = nil, baseline: Double? = nil,
        fidelity: Fidelity = .exact, provider: ProviderIdentity
    ) {
        self.data = data
        self.format = format
        self.size = size
        self.baseline = baseline
        self.fidelity = fidelity
        self.provider = provider
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.data == rhs.data && lhs.format == rhs.format && lhs.size?.width == rhs.size?.width
            && lhs.size?.height == rhs.size?.height && lhs.baseline == rhs.baseline && lhs.fidelity == rhs.fidelity
            && lhs.provider == rhs.provider
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(data)
        hasher.combine(format)
        hasher.combine(provider)
    }
}

/// Why an artifact is missing. Each failure class is reported separately
/// (ADR 0001, invariant 4).
public enum ArtifactFailure: Error, Sendable, Hashable, CustomStringConvertible {
    /// The provider cannot represent this input, for example a TeX error.
    case representation(String)
    /// The provider produced only a lossy result where fidelity is required.
    case fidelity(String)
    /// The work was cancelled.
    case cancelled
    /// No provider accepts the kind or format.
    case missingCapability(String)
    /// A resource budget ran out.
    case budgetExhausted(String)

    /// Stable class name.
    public var category: String {
        switch self {
        case .representation: "representation"
        case .fidelity: "fidelity"
        case .cancelled: "cancelled"
        case .missingCapability: "missing-capability"
        case .budgetExhausted: "budget-exhausted"
        }
    }

    public var description: String {
        switch self {
        case .representation(let detail), .fidelity(let detail), .missingCapability(let detail),
            .budgetExhausted(let detail):
            "\(category): \(detail)"
        case .cancelled: category
        }
    }
}

/// One render job: what to render and in which context.
public struct ArtifactJob: Sendable, Hashable {
    /// The cache key.
    public let key: RenderKey
    /// The occurrence kind.
    public let kind: Occurrence.Kind
    /// The effective input: TeX, diagram source or media destination.
    public let input: String
    /// Definitions in effect for math.
    public let context: MathContext
    /// Layout inputs.
    public let parameters: RenderParameters
}

/// Renders artifacts. Providers live outside the semantic core; they
/// receive values and return values, and never own a session or writer.
public protocol ArtifactProvider: Sendable {
    /// Name and version.
    var identity: ProviderIdentity { get }
    /// Media types the provider can produce, preferred first.
    var formats: [String] { get }
    /// Layout inputs its output depends on.
    var layoutDependencies: Set<LayoutDependency> { get }
    /// Whether the provider renders a kind.
    func accepts(_ kind: Occurrence.Kind) -> Bool
    /// Renders one job.
    func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact
}

/// Establishes math definitions in source order. Notation stays in the
/// math provider; the engine only sequences formulas.
public protocol MathContextProvider: Sendable {
    /// Name and version, part of every math key.
    var identity: ProviderIdentity { get }
    /// A cheap check: whether a formula can change the definitions.
    func mayDefine(_ tex: String) -> Bool
    /// The definitions in effect after a formula.
    func definitions(after tex: String, display: Bool, in context: MathContext) -> MathContext
}

/// Occurrences grouped by render key, in source order.
public struct ArtifactPlan: Sendable {
    /// One unit of reusable work and every occurrence bound to it.
    public struct Entry: Sendable {
        /// The job; its key identifies the work.
        public let job: ArtifactJob
        /// Occurrences bound to the result, in source order.
        public let occurrences: [OccurrenceID]
    }

    /// Entries in order of their first occurrence.
    public let entries: [Entry]
    /// The key of every rich occurrence.
    public let keys: [OccurrenceID: RenderKey]
    /// The math context of every math occurrence.
    public let contexts: [OccurrenceID: MathContext]
    /// Position of each key in ``entries``.
    private let positions: [RenderKey: Int]

    init(entries: [Entry], keys: [OccurrenceID: RenderKey], contexts: [OccurrenceID: MathContext]) {
        self.entries = entries
        self.keys = keys
        self.contexts = contexts
        positions = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($0.element.job.key, $0.offset) })
    }

    /// The entry for a key.
    public func entry(_ key: RenderKey) -> Entry? { positions[key].map { entries[$0] } }

    /// Plans the rich occurrences of a snapshot.
    ///
    /// Source order is established first; contexts are resolved in that
    /// order, before deduplication (ADR 0001, invariant 3).
    public static func make(
        _ snapshot: DocumentSnapshot, providers: [any ArtifactProvider], parameters: RenderParameters,
        mathContext: (any MathContextProvider)? = nil, preferredFormats: [String] = []
    ) -> ArtifactPlan {
        let ordered = snapshot.occurrences.enumerated().sorted { lhs, rhs in
            let left = lhs.element.span?.lowerBound ?? Int.max
            let right = rhs.element.span?.lowerBound ?? Int.max
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)

        var context = MathContext.empty
        var contexts: [OccurrenceID: MathContext] = [:]
        var keys: [OccurrenceID: RenderKey] = [:]
        var order: [RenderKey] = []
        var jobs: [RenderKey: ArtifactJob] = [:]
        var bound: [RenderKey: [OccurrenceID]] = [:]

        for occurrence in ordered where occurrence.kind.isRich {
            var effective = MathContext.empty
            let isMath: Bool
            switch occurrence.kind {
            case .inlineMath, .displayMath: isMath = true
            default: isMath = false
            }
            if isMath, let mathContext {
                effective = context
                contexts[occurrence.id] = context
                if mathContext.mayDefine(occurrence.payload) {
                    let display: Bool
                    if case .displayMath = occurrence.kind { display = true } else { display = false }
                    context = mathContext.definitions(after: occurrence.payload, display: display, in: context)
                }
            }
            let provider = providers.first { $0.accepts(occurrence.kind) }
            let format =
                provider.map { provider in
                    preferredFormats.first(where: provider.formats.contains) ?? provider.formats.first ?? "none"
                } ?? "none"
            var layout: [String] = []
            let dependencies = provider?.layoutDependencies ?? []
            if dependencies.contains(.width) { layout.append("w=\(parameters.width.map { "\($0)" } ?? "auto")") }
            if dependencies.contains(.scale) { layout.append("s=\(parameters.scale)") }
            if dependencies.contains(.theme) { layout.append("t=\(parameters.themeIdentity)") }
            if dependencies.contains(.fonts) { layout.append("f=\(parameters.fontsDigest)") }
            if dependencies.contains(.appearance) { layout.append("a=\(parameters.appearance.rawValue)") }
            let mathIdentity = isMath ? (mathContext?.identity.description ?? "no-macros") : ""
            let key = RenderKey(
                kind: occurrence.kind.name, inputDigest: ContentDigest.sha256Hex(occurrence.payload),
                contextDigest: isMath ? ContentDigest.sha256Hex(fields: [effective.digest, mathIdentity]) : "empty",
                provider: provider?.identity, format: format, layout: layout.joined(separator: ","))
            keys[occurrence.id] = key
            if jobs[key] == nil {
                order.append(key)
                jobs[key] = ArtifactJob(
                    key: key, kind: occurrence.kind, input: occurrence.payload, context: effective,
                    parameters: parameters)
            }
            bound[key, default: []].append(occurrence.id)
        }
        return ArtifactPlan(
            entries: order.map { Entry(job: jobs[$0]!, occurrences: bound[$0]!) }, keys: keys, contexts: contexts)
    }
}

/// What an ``ArtifactConverter`` made of an artifact.
public struct ArtifactConversion: Sendable, Hashable {
    /// The bytes in the target format.
    public let data: [UInt8]
    /// Whether the target format shows everything. A degraded conversion is
    /// left out under strict publication and reported in a preview.
    public let fidelity: RenderedArtifact.Fidelity
    /// Differences in spacing or size that lose no content. They are
    /// reported as warnings and never block publication.
    public let notes: [String]

    /// Creates a conversion.
    public init(data: [UInt8], fidelity: RenderedArtifact.Fidelity = .exact, notes: [String] = []) {
        self.data = data
        self.fidelity = fidelity
        self.notes = notes
    }
}

/// A deterministic conversion between artifact formats, for example
/// Presentation MathML to Office Math. Applied when a frozen build is
/// written, so one render serves several targets.
public struct ArtifactConverter: Sendable {
    /// Source media type.
    public let from: String
    /// Target media type.
    public let to: String
    /// Name and version, recorded in build manifests.
    public let identity: ProviderIdentity
    /// The conversion of the bytes alone; nil when the input has no faithful
    /// form in the target, and always for a converter that needs the job.
    public let convert: @Sendable ([UInt8]) -> [UInt8]?
    private let convertRendered: @Sendable (RenderedArtifact, ArtifactJob) -> ArtifactConversion?

    /// Creates a converter that needs only the bytes.
    public init(from: String, to: String, identity: ProviderIdentity, convert: @escaping @Sendable ([UInt8]) -> [UInt8]?) {
        self.from = from
        self.to = to
        self.identity = identity
        self.convert = convert
        convertRendered = { artifact, _ in convert(artifact.data).map { ArtifactConversion(data: $0) } }
    }

    /// Creates a converter that also reads what was rendered: the TeX or
    /// diagram source and the math definitions in effect. A target that is
    /// written from the source keeps what the rendered format cannot say.
    public init(
        from: String, to: String, identity: ProviderIdentity,
        convertRendered: @escaping @Sendable (RenderedArtifact, ArtifactJob) -> ArtifactConversion?
    ) {
        self.from = from
        self.to = to
        self.identity = identity
        convert = { _ in nil }
        self.convertRendered = convertRendered
    }

    /// Converts a rendered artifact; nil when it has no faithful form in the target.
    public func convert(_ artifact: RenderedArtifact, of job: ArtifactJob) -> ArtifactConversion? {
        convertRendered(artifact, job)
    }
}
