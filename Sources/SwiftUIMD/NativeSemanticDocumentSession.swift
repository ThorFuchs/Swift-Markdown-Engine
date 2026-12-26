// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation
import SwiftUI
import SwiftUIMDCore

/// NR09B.7b.4: value identity of one semantic source presentation. The
/// snapshot equality covers the complete admitted style. Width, appearance
/// and host bindings are presentation inputs, not parse keys.
package struct SemanticMarkdownRequest: Equatable, Sendable {
    package let source: MarkdownSourceRequest
    package let style: SemanticStyleSnapshot
    package let adjustments: SemanticStyleContract.ReaderThemeAdjustments
    /// NR10.5 R2b: a document the host already prepared. The session uses
    /// it as is and never parses; `source` is its exact source request.
    /// Its display projection is made in the session, not in a view init.
    package let prepared: PreparedMarkdownDocument?
    /// NR10.5 R2c: one top-level block of `prepared`; nil for the whole
    /// document. The plan keeps the whole document's context.
    package let block: PreparedNodeID?

    package init(source: MarkdownSourceRequest, style: SemanticStyleSnapshot,
        adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init()) {
        self.source = source
        self.style = style
        self.adjustments = adjustments
        self.prepared = nil
        self.block = nil
    }

    package init(document: PreparedMarkdownDocument, block: PreparedNodeID? = nil,
        style: SemanticStyleSnapshot,
        adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init()) {
        self.source = MarkdownSourceRequest(document.source, configuration: document.configuration,
            mathRecognition: document.mathRecognition)
        self.style = style
        self.adjustments = adjustments
        self.prepared = document
        self.block = block
    }

    /// Prepared documents compare by their content-derived revision, which
    /// already covers the exact source, configuration and math profile; the
    /// source text is compared byte for byte only for source requests.
    /// Every block view compares its inputs on every update, so this must
    /// not scale with the document (performance review P0-3).
    package static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.block == rhs.block, lhs.adjustments == rhs.adjustments, lhs.style == rhs.style else {
            return false
        }
        switch (lhs.prepared, rhs.prepared) {
        case let (left?, right?): return left.revision == right.revision
        case (nil, nil): return lhs.source == rhs.source
        default: return false
        }
    }
}

/// NR10.5 R2b: the key of one semantic plan. With the content-derived
/// revision (R2a), equal keys mean equal plans in every view and document.
struct SemanticPlanKey: Equatable {
    let revision: UUID
    let style: SemanticStyleSnapshot
    let adjustments: SemanticStyleContract.ReaderThemeAdjustments
    let mode: SemanticStyleContract.ResolvedThemeColorMode
    let admission: SpecialContentAdmission
}

/// 0.2.0 (P0-4): one semantic plan plus everything derived from it once
/// per revision and shared by every view of it: occurrence indexes by
/// top-level block, accessibility maps, link and endnote bindings per host
/// authority, and image-catalog admission per catalog.
@MainActor
final class SemanticSharedPlan {
    let key: SemanticPlanKey
    let plan: SemanticCompoundCompositionPlan

    init(key: SemanticPlanKey, plan: SemanticCompoundCompositionPlan) {
        self.key = key
        self.plan = plan
    }

    /// Performance review P1-1: a plan built off the main actor together
    /// with its whole-document indexes, so no view computes them on main.
    init(key: SemanticPlanKey, prewarmed: SemanticPrewarmedPlan) {
        self.key = key
        self.plan = prewarmed.plan
        self.richOccurrences = prewarmed.richOccurrences
        self.imageOccurrences = prewarmed.imageOccurrences
        self.inlineAccessibility = prewarmed.inlineAccessibility
        self.blockAccessibility = prewarmed.blockAccessibility
    }

    private(set) lazy var richOccurrences: [SemanticRichOccurrence] = plan.richOccurrences
    private(set) lazy var imageOccurrences: [SemanticImageOccurrence] = plan.imageOccurrences
    private(set) lazy var inlineAccessibility: [PreparedNodeID: SemanticInlineAccessibility] =
        plan.inlineAccessibility
    private(set) lazy var blockAccessibility: [PreparedNodeID: SemanticBlockAccessibility] =
        plan.blockAccessibility
    private lazy var richByTopLevel: [Int: [SemanticRichOccurrence]] =
        Dictionary(grouping: richOccurrences) { $0.id.path.first ?? -1 }
    private lazy var imagesByTopLevel: [Int: [SemanticImageOccurrence]] =
        Dictionary(grouping: imageOccurrences) { $0.id.path.first ?? -1 }
    /// Top-level blocks that hold a reference or are an endnote definition.
    private lazy var noteTopLevels: Set<Int> = {
        var result = Set<Int>()
        for target in plan.endnoteTargets {
            if let index = target.definitionBlockID.path.first { result.insert(index) }
            for site in target.references {
                if let index = site.blockID.path.first { result.insert(index) }
            }
        }
        return result
    }()

    /// Bindings per host authority. Each entry retains its authority, so a
    /// new object at a reused address never inherits another's decisions;
    /// at most `maximumBindings` authorities are kept per plan.
    private var linkBindings: [(owner: AnyObject, value: NativeSemanticLinks)] = []
    private var noteBindings: [(owner: AnyObject, value: NativeSemanticNotes)] = []
    static let maximumBindings = 4

    func links(for authority: any NativeLinkAuthority) -> NativeSemanticLinks {
        if let entry = linkBindings.first(where: { $0.owner === authority }) { return entry.value }
        let value = NativeSemanticLinks.prepare(authority: authority, plan: plan)
        if linkBindings.count >= Self.maximumBindings { linkBindings.removeFirst() }
        linkBindings.append((authority, value))
        return value
    }

    func notes(for navigator: any NativeDocumentNavigator) -> NativeSemanticNotes {
        if let entry = noteBindings.first(where: { $0.owner === navigator }) { return entry.value }
        let value = NativeSemanticNotes.prepare(navigator: navigator, plan: plan)
        if noteBindings.count >= Self.maximumBindings { noteBindings.removeFirst() }
        noteBindings.append((navigator, value))
        return value
    }
    var matchedCatalogs: [UUID: Bool] = [:]

    func richOccurrences(within block: PreparedNodeID?) -> [SemanticRichOccurrence] {
        guard let block, let index = block.path.first else { return richOccurrences }
        return (richByTopLevel[index] ?? []).filter { $0.id.path.starts(with: block.path) }
    }

    func imageOccurrences(within block: PreparedNodeID?) -> [SemanticImageOccurrence] {
        guard let block, let index = block.path.first else { return imageOccurrences }
        return (imagesByTopLevel[index] ?? []).filter { $0.id.path.starts(with: block.path) }
    }

    func involvesNotes(_ block: PreparedNodeID) -> Bool {
        guard let index = block.path.first else { return false }
        return noteTopLevels.contains(index)
    }
}

/// NR10.5 R2b: bounded, process-wide store of semantic plans shared by all
/// views, so many views of one document (or of identical blocks) build one
/// plan. Least recently used plans leave first; held values stay valid.
/// 0.2.0 (P0-4): it also holds the display projection of recent prepared
/// revisions and each plan's shared bindings (`SemanticSharedPlan`).
@MainActor
final class SemanticPlanStore {
    static let shared = SemanticPlanStore()
    static let maximumEntries = 64
    static let maximumDisplays = 8

    private var entries: [SemanticSharedPlan] = []
    private var displays: [PreparedDisplayDocument] = []
    private(set) var builds = 0
    private(set) var hits = 0
    private(set) var displayBuilds = 0
    private var definitions: [(revision: UUID, value: MathDefinitions)] = []

    init() {}

    /// The macro definitions of a prepared document, collected once per
    /// revision for every view of it.
    func mathDefinitions(for document: PreparedMarkdownDocument) -> MathDefinitions {
        if let entry = definitions.first(where: { $0.revision == document.revision }) { return entry.value }
        let value = MathDefinitions(document)
        if definitions.count >= Self.maximumDisplays { definitions.removeFirst() }
        definitions.append((document.revision, value))
        return value
    }

    func plan(for key: SemanticPlanKey, build: () throws -> SemanticCompoundCompositionPlan)
        rethrows -> (plan: SemanticCompoundCompositionPlan, built: Bool) {
        let shared = try shared(for: key, build: build)
        return (shared.entry.plan, shared.built)
    }

    func shared(for key: SemanticPlanKey, build: () throws -> SemanticCompoundCompositionPlan)
        rethrows -> (entry: SemanticSharedPlan, built: Bool) {
        if let index = entries.firstIndex(where: { $0.key == key }) {
            let entry = entries.remove(at: index)
            entries.append(entry)
            hits += 1
            return (entry, false)
        }
        let value = SemanticSharedPlan(key: key, plan: try build())
        builds += 1
        if entries.count >= Self.maximumEntries { entries.removeFirst() }
        entries.append(value)
        return (value, true)
    }

    /// The display projection of a prepared document, made once per
    /// revision for every view of it.
    func display(for document: PreparedMarkdownDocument) -> PreparedDisplayDocument {
        if let index = displays.firstIndex(where: { $0.revision == document.revision }) {
            let value = displays.remove(at: index)
            displays.append(value)
            return value
        }
        let value = NativeSemanticSignposts.interval("DisplayProjection") { PreparedDisplayDocument(document) }
        displayBuilds += 1
        if displays.count >= Self.maximumDisplays { displays.removeFirst() }
        displays.append(value)
        return value
    }

    var count: Int { entries.count }

    func contains(_ key: SemanticPlanKey) -> Bool { entries.contains { $0.key == key } }

    /// Performance review P1-2: native layouts shared by views of identical
    /// inputs, least recently used first out.
    static let maximumLayouts = 256
    private var layouts = LRUMap<SharedNativeLayoutKey, (value: NativeSemanticDocumentPreparation, owners: [AnyObject])>()
    private(set) var layoutHits = 0

    func layout(for key: SharedNativeLayoutKey) -> NativeSemanticDocumentPreparation? {
        guard let entry = layouts.value(for: key) else { return nil }
        layoutHits += 1
        return entry.value
    }

    func insert(layout value: NativeSemanticDocumentPreparation, for key: SharedNativeLayoutKey,
        owners: [AnyObject]) {
        layouts.set((value, owners), for: key)
        if layouts.count > Self.maximumLayouts { layouts.removeOldest() }
    }

    /// Performance review P1-1: adopts a plan built off the main actor.
    func insert(_ value: SemanticSharedPlan) {
        guard !contains(value.key) else { return }
        if entries.count >= Self.maximumEntries { entries.removeFirst() }
        entries.append(value)
    }

    /// Performance review P1-1: adopts a display projection built off the
    /// main actor.
    func insert(display value: PreparedDisplayDocument) {
        guard !displays.contains(where: { $0.revision == value.revision }) else { return }
        if displays.count >= Self.maximumDisplays { displays.removeFirst() }
        displays.append(value)
    }
}

/// Performance review P1-2: identity of a native layout across views. Equal
/// keys mean the same plan, width, block, attachments, artwork resolutions,
/// image catalog and host bindings. Hashing uses the cheap parts only.
struct SharedNativeLayoutKey: Hashable {
    fileprivate let native: NativeSemanticDocumentSession.NativeKey
    fileprivate let rich: NativeSemanticDocumentSession.RichKey?
    let images: UUID?
    let links: ObjectIdentifier?
    let navigator: ObjectIdentifier?

    func hash(into hasher: inout Hasher) {
        hasher.combine(native.plan.revision)
        hasher.combine(native.width)
        hasher.combine(native.block)
        hasher.combine(native.attachments.count)
    }
}

/// Performance review P1-1: everything a revision's views share, built in
/// one pass off the main actor.
struct SemanticPrewarmedPlan: Sendable {
    let display: PreparedDisplayDocument
    let plan: SemanticCompoundCompositionPlan
    let richOccurrences: [SemanticRichOccurrence]
    let imageOccurrences: [SemanticImageOccurrence]
    let inlineAccessibility: [PreparedNodeID: SemanticInlineAccessibility]
    let blockAccessibility: [PreparedNodeID: SemanticBlockAccessibility]

    static func build(_ document: PreparedMarkdownDocument, selection: SemanticStyleSelection,
        admission: SpecialContentAdmission) -> Self? {
        let display = PreparedDisplayDocument(document)
        guard let plan = SemanticCompoundCompositionPlan.prepare(display, selection: selection,
            admission: admission) else { return nil }
        return .init(display: display, plan: plan, richOccurrences: plan.richOccurrences,
            imageOccurrences: plan.imageOccurrences, inlineAccessibility: plan.inlineAccessibility,
            blockAccessibility: plan.blockAccessibility)
    }
}

/// One immutable, revision-consistent presentation: the width-specific
/// preparation plus the bindings admitted for exactly that preparation.
@MainActor
struct NativeSemanticPresentation {
    let display: PreparedDisplayDocument
    let plan: SemanticCompoundCompositionPlan
    let preparation: NativeSemanticDocumentPreparation
    let codeHighlights: NativeSemanticCodeHighlights?
    let richArtwork: NativeSemanticRichArtwork?
    let images: NativeSemanticImages?
    /// NR09C.1: revision-scoped host link grants; nil without an authority.
    let links: NativeSemanticLinks?
    /// NR09C.3: revision-scoped endnote navigation; nil without a navigator.
    var notes: NativeSemanticNotes? = nil
    /// 0.2.0 (P0-5): the collapsed gap to the previous top-level block of a
    /// block view with `.documentFlow` edges; 0 otherwise.
    var topInset: Double = 0
}

/// Every value that selects what is shown. Provider and catalog identities
/// are object identities; the providers themselves are passed to `load`.
struct NativeSemanticPresentationInputs: Equatable {
    let request: SemanticMarkdownRequest
    let mode: SemanticStyleContract.ResolvedThemeColorMode
    /// Whole points; the container measures and rounds.
    let width: Double
    let imageCatalog: UUID?
    let highlightProvider: ObjectIdentifier?
    /// The code theme of the current mode; nil uses the default themes.
    let codeTheme: NativeCodeTheme?
    let richProvider: ObjectIdentifier?
    /// A host's explicit artwork size; outside 1...128 the size derives
    /// from the style.
    let mathPointSize: Double
    /// NR09C.1: identity of the host link authority, if any.
    var linkAuthority: ObjectIdentifier? = nil
    /// NR09C.3: identity of the host document navigator, if any.
    var navigator: ObjectIdentifier? = nil
    /// NR09C.3b: language of prepared spoken labels (inline attachments).
    var language: SemanticAccessibilityStrings.Language = .english
    /// NR10.5 R1: which typed sources are special content; part of the
    /// plan identity.
    var admission: SpecialContentAdmission = .standard
    /// NR10.5 R3: artwork engines for admitted special content; an explicit
    /// rich provider takes precedence.
    var engineCatalog: MarkdownEngineCatalog = .none
    /// 0.2.0 (P0-5): the outer edges of a block view.
    var edges: MarkdownBlockEdges = .hostOwned

    /// Inputs that make a previous result wrong rather than merely
    /// provisional (another width or binding set stays readable meanwhile).
    func sameDocument(as other: Self) -> Bool {
        request == other.request && mode == other.mode && admission == other.admission
    }

    /// 0.2.0 (P0-3): equal apart from the prepared document and the block.
    func samePresentationInputs(as other: Self) -> Bool {
        request.style == other.request.style && request.adjustments == other.request.adjustments &&
            mode == other.mode && width == other.width && highlightProvider == other.highlightProvider &&
            codeTheme == other.codeTheme && richProvider == other.richProvider &&
            mathPointSize == other.mathPointSize && linkAuthority == other.linkAuthority &&
            navigator == other.navigator && language == other.language && admission == other.admission &&
            engineCatalog == other.engineCatalog && edges == other.edges
    }
}

enum NativeSemanticPresentationPhase {
    case idle
    case loading
    case ready(NativeSemanticPresentation)
    case failed(String)
}

struct NativeSemanticSessionStatistics: Equatable {
    let planBuilds: Int
    let nativePreparations: Int
    let analysisAttempts: Int
    let renderRequests: Int
    let staleDiscards: Int
    /// 0.2.0 (P0-3): new revisions a block view answered by keeping its
    /// presentation (equal block content key and bindings).
    var keptPresentations: Int = 0
    /// 0.2.0 (P0-2): artworks bound from the shared engine cache without
    /// a request.
    var cachedArtworkBindings: Int = 0
    /// 0.2.0 (P0-2): `RichArtifactError.busy` answers that were retried.
    var busyRetries: Int = 0
}

/// Main-actor publication of the semantic pipeline. Portable preparation
/// runs on the shared cache actor. Each layer is cached by its own key:
/// document (source), plan (document + style + appearance), images
/// (revision + catalog), highlight analysis (revision + provider), rich
/// resolutions (plan + engines; results themselves are content-keyed in the
/// engine host) and native preparation (plan + width + inline attachment
/// set). An obsolete generation never publishes.
@Observable @MainActor
final class NativeSemanticDocumentSession {
    private(set) var phase: NativeSemanticPresentationPhase = .idle
    /// 0.2.0 (P0-6): the last failure concerns only the block of a block
    /// view (its native preparation or membership), not the document.
    @ObservationIgnored private(set) var failureIsBlockLocal = false
    @ObservationIgnored private var current: NativeSemanticPresentationInputs?
    @ObservationIgnored private let prepareSource:
        @Sendable (MarkdownSourceRequest) async throws -> PreparedDisplayDocument
    @ObservationIgnored private var generation = UUID()

    @ObservationIgnored private var display: (source: MarkdownSourceRequest, value: PreparedDisplayDocument)?
    @ObservationIgnored private var plan: (key: PlanKey, value: SemanticSharedPlan)?
    @ObservationIgnored private var images: (key: ImageKey, value: NativeSemanticImages)?
    @ObservationIgnored private var analysis: (key: AnalysisKey, value: PreparedCodeHighlights)?
    @ObservationIgnored private var rich: (key: RichKey, value: [PreparedNodeID: NativeRichResolution])?
    @ObservationIgnored private var native: (key: NativeKey, value: NativeSemanticDocumentPreparation)?

    @ObservationIgnored private var planBuilds = 0
    @ObservationIgnored private var nativePreparations = 0
    @ObservationIgnored private var analysisAttempts = 0
    @ObservationIgnored private var renderRequests = 0
    @ObservationIgnored private var staleDiscards = 0
    @ObservationIgnored private var keptPresentations = 0
    @ObservationIgnored private var cachedArtworkBindings = 0
    @ObservationIgnored private var busyRetries = 0

    fileprivate typealias PlanKey = SemanticPlanKey
    private struct ImageKey: Equatable {
        let revision: UUID
        let catalog: UUID
        let language: SemanticAccessibilityStrings.Language
        let block: PreparedNodeID?
    }
    /// Provider: the explicit provider's object identity, or the catalog
    /// annotation engine's identity (NR10.5 R4). Block: the scope of a
    /// block view's analysis (0.2.0).
    private struct AnalysisKey: Equatable {
        let revision: UUID
        let provider: AnyHashable
        var block: PreparedNodeID? = nil
    }
    /// 0.2.0 (P0-2): the engines are an explicit provider's identity or a
    /// catalog; results are keyed by content in the engine host.
    fileprivate enum RichEngines: Equatable {
        case provider(String)
        case catalog(MarkdownEngineCatalog)
    }
    /// Everything a request derives from: the plan's content and style, but
    /// reader adjustments only where they size the artwork (no explicit size),
    /// so an adjustment never asks an engine again for equal requests.
    fileprivate struct RichKey: Equatable {
        let revision: UUID
        let style: SemanticStyleSnapshot
        let mode: SemanticStyleContract.ResolvedThemeColorMode
        let admission: SpecialContentAdmission
        let adjustments: SemanticStyleContract.ReaderThemeAdjustments?
        let mathPointSize: Double
        let engines: RichEngines

        init(plan: SemanticPlanKey, mathPointSize: Double, engines: RichEngines) {
            revision = plan.revision
            style = plan.style
            mode = plan.mode
            admission = plan.admission
            adjustments = (1...128).contains(mathPointSize) ? nil : plan.adjustments
            self.mathPointSize = mathPointSize
            self.engines = engines
        }
    }
    fileprivate struct NativeKey: Equatable {
        let plan: PlanKey
        let width: Double
        /// NR10.5 R2c: the one top-level block of a block view.
        let block: PreparedNodeID?
        let attachments: Set<PreparedNodeID>
        let links: Set<PreparedNodeID>
        let notes: Set<PreparedNodeID>
        let language: SemanticAccessibilityStrings.Language
    }

    @ObservationIgnored private let plans: SemanticPlanStore
    /// NR10.5 R3: engine host; views share `MarkdownEngineHost.shared`.
    @ObservationIgnored private let engines: MarkdownEngineHost
    @ObservationIgnored private var leases: [String: MarkdownEngineLease] = [:]
    @ObservationIgnored private var annotationLease: MarkdownEngineLease?
    /// 0.2.0 (P0-3): link activations of a kept presentation reach the
    /// current revision's occurrence.
    @ObservationIgnored private let rebase = NativeSemanticRebase()

    /// `plans` defaults to a private store; views share `SemanticPlanStore.shared`.
    init(cache: MarkdownPreparationCache = .init(), plans: SemanticPlanStore = .init(),
        engines: MarkdownEngineHost = .init()) {
        prepareSource = { request in try await cache.prepare(request) }
        self.plans = plans
        self.engines = engines
    }

    /// NR10.5 R3: this session no longer needs its engines; an engine no
    /// other session leases is released once its requests have finished.
    func releaseEngines() {
        leases = [:]
        annotationLease = nil
    }

    // Test seam: deterministic delay/failure without a sleeping race.
    init(prepare: @escaping @Sendable (MarkdownSourceRequest) async throws -> PreparedDisplayDocument) {
        prepareSource = prepare
        plans = .init()
        engines = .init()
    }

    /// Another document or appearance never shows the old result.
    func phase(for inputs: NativeSemanticPresentationInputs) -> NativeSemanticPresentationPhase {
        // Read `phase` first, so a view that sees `.loading` for not yet
        // presented inputs still observes the presentation that follows.
        let value = phase
        guard let current, current.sameDocument(as: inputs) else { return .loading }
        return value
    }

    func statistics() -> NativeSemanticSessionStatistics {
        .init(planBuilds: planBuilds, nativePreparations: nativePreparations,
            analysisAttempts: analysisAttempts, renderRequests: renderRequests,
            staleDiscards: staleDiscards, keptPresentations: keptPresentations,
            cachedArtworkBindings: cachedArtworkBindings, busyRetries: busyRetries)
    }

    /// The synchronous part of one presentation, up to its first
    /// publication. Highlight analysis and rich artwork continue from it.
    private struct Stage {
        let inputs: NativeSemanticPresentationInputs
        let token: UUID
        let display: PreparedDisplayDocument
        let shared: SemanticSharedPlan
        let images: NativeSemanticImages?
        let links: NativeSemanticLinks?
        let notes: NativeSemanticNotes?
        let richKey: RichKey?
        /// P0-1: an explicit provider's registration with the engine host.
        let providerRegistration: MarkdownArtworkEngineRegistration?
        let highlighting: NativeCodeHighlightOptions?
        /// P0-4: a block view's document reduced to its block.
        let scoped: PreparedDisplayDocument?
        let topInset: Double
        /// P1-2: the host objects whose bindings a shared layout carries;
        /// a shared entry retains them, so their identities stay unique.
        var owners: [AnyObject] = []

        var plan: SemanticCompoundCompositionPlan { shared.plan }

        /// NR10.5 R2c: a block view binds only occurrences inside its block.
        func contains(_ id: PreparedNodeID) -> Bool {
            guard let block = inputs.request.block else { return true }
            return id.path.starts(with: block.path)
        }

        func registration(for kind: SpecialContentKind) -> MarkdownArtworkEngineRegistration? {
            providerRegistration ?? inputs.engineCatalog.artworkEngine(for: kind)
        }
    }
    /// The stage of the current generation and whether its asynchronous
    /// steps (highlighting, artwork) completed.
    @ObservationIgnored private var lastStage: Stage?
    @ObservationIgnored private var finished = false
    /// P0-2: an engine stayed busy for an occurrence; asked again later.
    @ObservationIgnored private var pendingBusy = false
    /// P0-3/P0-5: the document-flow gap of a kept presentation, which wins
    /// over its stage's gap in every later publication.
    @ObservationIgnored private var keptTopInset: Double?
    /// P0-2: rounds of asking a busy engine again after its retries.
    static let busyRounds = 2

    private func begin(_ inputs: NativeSemanticPresentationInputs) -> UUID {
        let token = UUID()
        generation = token
        lastStage = nil
        finished = false
        pendingBusy = false
        keptTopInset = nil
        rebase.set(from: nil, to: nil)
        let sameDocument = current?.sameDocument(as: inputs) ?? false
        current = inputs
        if !sameDocument { phase = .loading }
        return token
    }

    private func stale(_ token: UUID) -> Bool {
        if generation != token { staleDiscards += 1; return true }
        return Task.isCancelled
    }

    private func fail(_ reason: String, blockLocal: Bool) {
        failureIsBlockLocal = blockLocal
        phase = .failed(reason)
    }

    private var isReady: Bool {
        if case .ready = phase { return true }
        return false
    }

    /// NR10.5 R2b: host-prepared input; no parse. The projection is made
    /// once per content revision, shared by every view (0.2.0, P0-4).
    private func preparedDisplay(_ inputs: NativeSemanticPresentationInputs,
        _ prepared: PreparedMarkdownDocument) -> PreparedDisplayDocument {
        if let cached = self.display, cached.value.revision == prepared.revision {
            return cached.value
        }
        let value = plans.display(for: prepared)
        self.display = (inputs.request.source, value)
        return value
    }

    /// 0.2.0 (P0-3): a block view whose block kept its content key keeps
    /// its presentation for a new document revision: no new layout, no
    /// artwork or code requests, no flash. Link activations are rebased to
    /// the current revision. Not kept when the block's images, endnote
    /// navigation, the macros defined before its formulas or any other
    /// input changed.
    private func keep(_ inputs: NativeSemanticPresentationInputs) -> Bool {
        guard let current, let stage = lastStage, stage.token == generation, isReady,
              let newBlockID = inputs.request.block, let newDocument = inputs.request.prepared,
              let presentedBlockID = stage.inputs.request.block,
              let presentedDocument = stage.inputs.request.prepared,
              newDocument.revision != current.request.prepared?.revision,
              inputs.samePresentationInputs(as: current),
              let newBlock = newDocument.topLevelBlock(newBlockID),
              let presentedBlock = presentedDocument.topLevelBlock(presentedBlockID),
              newBlock.contentKey == presentedBlock.contentKey else { return false }
        // A source-exact image catalog changes with every revision; it only
        // matters to a block that has images.
        if inputs.imageCatalog != current.imageCatalog,
           !stage.shared.imageOccurrences(within: presentedBlockID).isEmpty { return false }
        // A formula's artwork depends on the macros defined before it.
        if stage.shared.richOccurrences(within: presentedBlockID).contains(where: {
            $0.source.kind == .mathInline || $0.source.kind == .mathDisplay
        }), plans.mathDefinitions(for: newDocument).sources(before: newBlockID)
            != plans.mathDefinitions(for: presentedDocument).sources(before: presentedBlockID) { return false }
        // Endnote anchors and backlinks are revision-scoped scroll targets.
        if inputs.navigator != nil, stage.shared.involvesNotes(presentedBlockID) { return false }
        self.current = inputs
        rebase.set(from: presentedBlockID, to: newBlockID)
        keptPresentations += 1
        guard case .ready(var value) = phase else { return true }
        if inputs.edges == .documentFlow {
            let gap = newDocument.gap(before: newBlockID, selection: stage.plan.selection) ?? 0
            keptTopInset = gap
            value.topInset = gap
        }
        // Always republish the same presentation: the view that rendered the
        // new inputs observes it and draws without a new layout.
        phase = .ready(value)
        return true
    }

    /// NR10.5 R2c: a host-prepared document is presented synchronously, in
    /// the update that learns the container width, without a placeholder.
    /// Source requests keep the asynchronous path through `load`.
    func present(_ inputs: NativeSemanticPresentationInputs, resources: NativeImageResources?,
        highlighting: NativeCodeHighlightOptions?,
        richProvider: (any NativeRichArtifactProvider)?,
        links linkAuthority: (any NativeLinkAuthority)? = nil,
        navigator: (any NativeDocumentNavigator)? = nil) {
        guard let prepared = inputs.request.prepared, inputs.width > 0 else { return }
        if current == inputs, isReady { return }
        if keep(inputs) { return }
        let token = begin(inputs)
        lastStage = stage(inputs, token: token, display: preparedDisplay(inputs, prepared),
            resources: resources, highlighting: highlighting, richProvider: richProvider,
            links: linkAuthority, navigator: navigator)
    }

    func load(_ inputs: NativeSemanticPresentationInputs, resources: NativeImageResources?,
        highlighting: NativeCodeHighlightOptions?,
        richProvider: (any NativeRichArtifactProvider)?,
        links linkAuthority: (any NativeLinkAuthority)? = nil,
        navigator: (any NativeDocumentNavigator)? = nil) async {
        guard !Task.isCancelled else { return }
        if (current == inputs && isReady) || keep(inputs) {
            // Already shown (synchronously, or kept): continue the
            // asynchronous steps of exactly this generation if they are owed.
            guard let stage = lastStage, stage.token == generation, !finished else { return }
            await finish(stage, highlighting: highlighting, richProvider: richProvider)
            return
        }
        let token = begin(inputs)
        // 1. Portable document (cache actor).
        let display: PreparedDisplayDocument
        if let prepared = inputs.request.prepared {
            display = preparedDisplay(inputs, prepared)
        } else if let cached = self.display, cached.source == inputs.request.source {
            display = cached.value
        } else {
            do {
                let value = try await prepareSource(inputs.request.source)
                if stale(token) { return }
                self.display = (inputs.request.source, value)
                display = value
            } catch {
                guard generation == token else { staleDiscards += 1; return }
                if Task.isCancelled || error is CancellationError {
                    phase = .idle
                } else {
                    fail(String(describing: error), blockLocal: false)
                }
                return
            }
        }
        guard let stage = self.stage(inputs, token: token, display: display, resources: resources,
            highlighting: highlighting, richProvider: richProvider, links: linkAuthority,
            navigator: navigator) else { return }
        lastStage = stage
        await finish(stage, highlighting: highlighting, richProvider: richProvider)
    }

    /// 2. Semantic plan, 3. image catalog, links and notes, cached artwork
    /// and code runs, first publication.
    private func stage(_ inputs: NativeSemanticPresentationInputs, token: UUID,
        display: PreparedDisplayDocument, resources: NativeImageResources?,
        highlighting: NativeCodeHighlightOptions?,
        richProvider: (any NativeRichArtifactProvider)?,
        links linkAuthority: (any NativeLinkAuthority)?,
        navigator: (any NativeDocumentNavigator)?) -> Stage? {
        let block = inputs.request.block
        var scopedBlock: PreparedBlock?
        if let block {
            guard let value = display.document.topLevelBlock(block) else {
                fail(NativeSemanticSessionFailure.blockOutsideDocument.description, blockLocal: true)
                return nil
            }
            scopedBlock = value
        }
        let shared: SemanticSharedPlan
        let planKey = PlanKey(revision: display.revision, style: inputs.request.style,
            adjustments: inputs.request.adjustments, mode: inputs.mode, admission: inputs.admission)
        do {
            if let cached = self.plan, cached.key == planKey {
                shared = cached.value
            } else {
                let value = try plans.shared(for: planKey) {
                    let selection = try SemanticStyleSelection(snapshot: inputs.request.style,
                        mode: inputs.mode, adjustments: inputs.request.adjustments)
                    guard let value = NativeSemanticSignposts.interval("SemanticPlan", {
                        SemanticCompoundCompositionPlan.prepare(display, selection: selection,
                            admission: inputs.admission)
                    }) else {
                        throw NativeSemanticSessionFailure.compositionRefused
                    }
                    return value
                }
                if value.built { planBuilds += 1 }
                self.plan = (planKey, value.entry)
                shared = value.entry
            }
        } catch {
            guard generation == token else { staleDiscards += 1; return nil }
            if Task.isCancelled || error is CancellationError {
                phase = .idle
            } else {
                fail(String(describing: error), blockLocal: false)
            }
            return nil
        }
        let plan = shared.plan

        // 3. Source-exact image catalog (synchronous, no decoding). A block
        // view binds its own images within its own budget (P0-4).
        var images: NativeSemanticImages?
        if let resources {
            let key = ImageKey(revision: display.revision, catalog: resources.identity,
                language: inputs.language, block: block)
            if let cached = self.images, cached.key == key {
                images = cached.value
            } else {
                let matches: Bool
                if let known = shared.matchedCatalogs[resources.identity] {
                    matches = known
                } else {
                    matches = resources.matches(source: display.document.source)
                    shared.matchedCatalogs[resources.identity] = matches
                }
                let value = NativeSemanticImages.prepare(resources: resources, display: display, plan: plan,
                    strings: SemanticAccessibilityStrings(inputs.language),
                    occurrences: shared.imageOccurrences(within: block),
                    spoken: shared.inlineAccessibility, sourceMatches: matches)
                self.images = (key, value)
                images = value
            }
        }

        // NR09C.1: host link admission once per revision and authority,
        // shared by every view of the revision (P0-4).
        var links: NativeSemanticLinks?
        if let linkAuthority {
            var value = shared.links(for: linkAuthority)
            if block != nil { value.rebase = rebase }
            links = value
        }

        // NR09C.3: endnote navigation once per revision and navigator.
        var notes: NativeSemanticNotes?
        if let navigator {
            let value = shared.notes(for: navigator)
            notes = value
        }

        // P0-1/P0-2: an explicit provider (precedence) or the catalog.
        let providerRegistration = richProvider.map { engines.registration(for: $0) }
        let richKey: RichKey?
        if let providerRegistration {
            richKey = RichKey(plan: planKey, mathPointSize: inputs.mathPointSize,
                engines: .provider(providerRegistration.identity))
        } else if !inputs.engineCatalog.isEmpty {
            richKey = RichKey(plan: planKey, mathPointSize: inputs.mathPointSize,
                engines: .catalog(inputs.engineCatalog))
        } else {
            richKey = nil
        }
        if let richKey, rich?.key != richKey { rich = (richKey, [:]) }

        let scoped = scopedBlock.map { PreparedDisplayDocument(display.document.scoped(to: $0)) }
        var topInset = 0.0
        if inputs.edges == .documentFlow, let block {
            topInset = display.document.gap(before: block, selection: plan.selection) ?? 0
        }
        let stage = Stage(inputs: inputs, token: token, display: display, shared: shared, images: images,
            links: links, notes: notes, richKey: richKey, providerRegistration: providerRegistration,
            highlighting: highlighting, scoped: scoped, topInset: topInset,
            owners: [linkAuthority as AnyObject?, navigator as AnyObject?].compactMap { $0 })

        // P0-2: artwork the engine host already holds is bound now, in the
        // same update, so an edit never flashes a formula's source.
        bindCachedArtwork(stage)
        // P0-4: code blocks whose runs are cached are highlighted now.
        bindCachedHighlights(stage)
        return publish(stage) ? stage : nil
    }

    /// The request for one occurrence: kind and exact source, appearance,
    /// the size and ink of its role (P0-7), or the host's explicit size.
    private func artworkRequest(_ occurrence: SemanticRichOccurrence, stage: Stage) -> RichArtifactRequest? {
        let style = stage.plan.artworkStyle(for: occurrence.id)
        let explicit = stage.inputs.mathPointSize
        return RichArtifactRequest(content: occurrence.source,
            appearance: stage.inputs.mode == .dark ? .dark : .light,
            mathPointSize: (1...128).contains(explicit) ? explicit : style.pointSize,
            foreground: style.ink,
            mathDefinitions: plans.mathDefinitions(for: stage.display.document).sources(before: occurrence.id))
    }

    private func bindCachedArtwork(_ stage: Stage) {
        guard let richKey = stage.richKey, rich?.key == richKey else { return }
        let occurrences = stage.shared.richOccurrences(within: stage.inputs.request.block)
            .prefix(NativeSemanticRichArtwork.maximumOccurrences)
        for occurrence in occurrences where rich?.value[occurrence.id] == nil {
            guard let registration = stage.registration(for: occurrence.source.kind),
                  let request = artworkRequest(occurrence, stage: stage),
                  let art = engines.cachedArtwork(request, identity: registration.identity) else { continue }
            rich?.value[occurrence.id] = .ready(art)
            cachedArtworkBindings += 1
        }
    }

    /// The code-run identity and analyser of this stage: an explicit
    /// provider wins; otherwise the catalog's annotation engine.
    private func highlighter(_ stage: Stage) -> (key: AnyHashable, identity: String)? {
        if let options = stage.highlighting {
            return (AnyHashable(ObjectIdentifier(options.provider)),
                engines.identity(of: options.provider, declared: nil))
        }
        if let annotation = stage.inputs.engineCatalog.annotationEngine {
            return (AnyHashable(annotation.identity), annotation.identity)
        }
        return nil
    }

    private func bindCachedHighlights(_ stage: Stage) {
        guard let scoped = stage.scoped, let highlighter = highlighter(stage) else { return }
        let key = AnalysisKey(revision: scoped.revision, provider: highlighter.key,
            block: stage.inputs.request.block)
        guard analysis?.key != key, !CodeHighlightInput.collect(scoped).isEmpty,
              let value = engines.cachedHighlights(scoped, identity: highlighter.identity) else { return }
        analysis = (key, value)
    }

    private func publish(_ stage: Stage) -> Bool {
        let inputs = stage.inputs, plan = stage.plan, display = stage.display
        let block = inputs.request.block
        let resolutions = stage.richKey != nil && rich?.key == stage.richKey ? rich?.value ?? [:] : [:]
        let artwork = stage.richKey == nil ? nil : NativeSemanticRichArtwork.prepare(resolutions, plan: plan,
            strings: SemanticAccessibilityStrings(inputs.language), within: block,
            occurrences: stage.shared.richOccurrences(within: block),
            spoken: stage.shared.inlineAccessibility)
        var attachments: [PreparedNodeID: NativeInlineAttachment] = [:]
        for (id, value) in stage.images?.inlineAttachments ?? [:] where stage.contains(id) {
            attachments[id] = value
        }
        for (id, value) in artwork?.inlineAttachments ?? [:] where stage.contains(id) {
            attachments[id] = value
        }
        let nativeKey = NativeKey(plan: stage.shared.key, width: inputs.width, block: block,
            attachments: Set(attachments.keys),
            links: Set(stage.links?.tokensByRun.keys.map { $0 } ?? []),
            notes: Set(stage.notes?.tokensByRun.keys.map { $0 } ?? []),
            language: inputs.language)
        let preparation: NativeSemanticDocumentPreparation
        let sharedKey = SharedNativeLayoutKey(native: nativeKey, rich: stage.richKey,
            images: inputs.imageCatalog, links: inputs.linkAuthority, navigator: inputs.navigator)
        if let cached = native, cached.key == nativeKey {
            preparation = cached.value
        } else if let shared = plans.layout(for: sharedKey) {
            // P1-2: a recreated view (for example a row a lazy stack scrolled
            // back in) reuses the layout of an identical earlier view.
            native = (nativeKey, shared)
            preparation = shared
        } else {
            let value: NativeSemanticDocumentPreparation
            do {
                guard let prepared = try NativeSemanticSignposts.interval("NativeLayout", {
                    try NativeSemanticSequenceRenderer.prepare(plan,
                        availableWidth: inputs.width, attachments: attachments, links: stage.links,
                        notes: stage.notes, block: block,
                        blockAccessibility: stage.shared.blockAccessibility)
                }) else {
                    throw NativeSemanticSessionFailure.preparationRefused
                }
                value = prepared
            } catch let refusal as NativeSemanticProfileRefusal {
                // NR09B.7c.1: the explicit profile refusal is published as is.
                fail(refusal.description, blockLocal: false)
                return false
            } catch {
                fail(String(describing: NativeSemanticSessionFailure.preparationRefused),
                    blockLocal: block != nil)
                return false
            }
            nativePreparations += 1
            native = (nativeKey, value)
            plans.insert(layout: value, for: sharedKey, owners: stage.owners)
            preparation = value
        }
        var codeHighlights: NativeSemanticCodeHighlights?
        // An explicit provider wins; otherwise the catalog's annotation engine.
        // Themes: the host's (palette or options) for this mode, else defaults.
        if let analysis, analysis.key.revision == display.revision, analysis.key.block == block,
           let highlighter = highlighter(stage), analysis.key.provider == highlighter.key {
            let theme = inputs.codeTheme ?? (inputs.mode == .dark ? .dark : .light)
            codeHighlights = NativeSemanticCodeHighlights.prepare(analysis.value,
                display: stage.scoped ?? display, preparation: preparation, theme: theme)
        }
        failureIsBlockLocal = false
        phase = .ready(.init(display: display, plan: plan, preparation: preparation,
            codeHighlights: codeHighlights, richArtwork: artwork, images: stage.images, links: stage.links,
            notes: stage.notes, topInset: keptTopInset ?? stage.topInset))
        return true
    }

    /// 4. Highlight analysis and 5. rich artwork; readable sources stay
    /// visible meanwhile.
    private func finish(_ stage: Stage, highlighting: NativeCodeHighlightOptions?,
        richProvider: (any NativeRichArtifactProvider)?) async {
        let token = stage.token, display = stage.display

        // 4. Highlight analysis.
        if let scoped = stage.scoped {
            // P0-4: a block view analyses its own block, cached per code
            // block by (engine, language, exact source).
            if let highlighter = highlighter(stage), !CodeHighlightInput.collect(scoped).isEmpty {
                let key = AnalysisKey(revision: scoped.revision, provider: highlighter.key,
                    block: stage.inputs.request.block)
                if analysis?.key != key {
                    analysisAttempts += 1
                    let analyzer: (any CodeHighlightProvider)?
                    if let options = stage.highlighting {
                        analyzer = options.provider
                    } else if let annotation = stage.inputs.engineCatalog.annotationEngine {
                        if annotationLease?.identity != annotation.identity {
                            annotationLease = engines.lease(annotation.identity)
                        }
                        analyzer = try? engines.annotationEngine(for: annotation)
                    } else {
                        analyzer = nil
                    }
                    if let analyzer, let value = try? await engines.analyzeBlock(scoped,
                        identity: highlighter.identity, analyze: { try await analyzer.prepare($0) }) {
                        if stale(token) { return }
                        analysis = (key, value)
                        guard publish(stage) else { return }
                    } else if stale(token) {
                        return
                    }
                }
            }
        } else if let highlighting = stage.highlighting {
            // Whole document: once per revision and provider instance.
            let key = AnalysisKey(revision: display.revision,
                provider: AnyHashable(ObjectIdentifier(highlighting.provider)))
            if analysis?.key != key {
                analysisAttempts += 1
                if let value = try? await highlighting.provider.prepare(display) {
                    if stale(token) { return }
                    analysis = (key, value)
                    guard publish(stage) else { return }
                } else if stale(token) {
                    return
                }
            }
        } else if let annotation = stage.inputs.engineCatalog.annotationEngine,
                  !CodeHighlightInput.collect(display).isEmpty {
            // NR10.5 R4: the catalog's annotation engine starts only for a
            // document with code; its analysis is shared by every view.
            let key = AnalysisKey(revision: display.revision, provider: AnyHashable(annotation.identity))
            if analysis?.key != key {
                analysisAttempts += 1
                if annotationLease?.identity != annotation.identity {
                    annotationLease = engines.lease(annotation.identity)
                }
                if let value = try? await engines.analyze(display, with: annotation) {
                    if stale(token) { return }
                    analysis = (key, value)
                    guard publish(stage) else { return }
                } else if stale(token) {
                    return
                }
            }
        }

        // 5. Artwork through the engine host; readable sources stay visible.
        if let richKey = stage.richKey {
            await renderWithEngines(stage, richKey: richKey)
            if stale(token) { return }
            flushPublish()
            // P0-2: an engine that stayed busy is asked again a little later,
            // without waiting for another input change.
            var round = 0
            while pendingBusy, round < Self.busyRounds {
                round += 1
                do { try await Task.sleep(for: .milliseconds(300 * round)) } catch { return }
                if stale(token) { return }
                await renderWithEngines(stage, richKey: richKey)
                if stale(token) { return }
                flushPublish()
            }
        }
        if generation == token, !pendingBusy { finished = true }
    }

    /// NR10.5 R3: occurrences grouped by engine; engines run concurrently,
    /// each in document order under its own limit. Kinds without an engine
    /// keep their readable source. 0.2.0: an explicit provider is one more
    /// engine of the host (P0-1, P0-2).
    private func renderWithEngines(_ stage: Stage, richKey: RichKey) async {
        let occurrences = stage.shared.richOccurrences(within: stage.inputs.request.block)
            .prefix(NativeSemanticRichArtwork.maximumOccurrences)
        var groups: [(registration: MarkdownArtworkEngineRegistration, items: [SemanticRichOccurrence])] = []
        let done = rich?.key == richKey ? rich?.value ?? [:] : [:]
        for occurrence in occurrences where done[occurrence.id] == nil {
            guard let registration = stage.registration(for: occurrence.source.kind) else { continue }
            if let index = groups.firstIndex(where: { $0.registration.identity == registration.identity }) {
                groups[index].items.append(occurrence)
            } else {
                groups.append((registration, [occurrence]))
            }
        }
        // Leases only for engines this document still needs.
        var needed: [String: MarkdownEngineLease] = [:]
        for group in groups {
            let identity = group.registration.identity
            needed[identity] = leases[identity] ?? engines.lease(identity)
        }
        leases = needed
        pendingBusy = false
        guard !groups.isEmpty else { return }
        engineStage = stage
        let token = stage.token
        // One main-actor task per engine; cancelling the load cancels them.
        let tasks = groups.map { group in
            let registration = group.registration, items = group.items
            return Task { @MainActor [weak self] in
                await self?.renderGroup(items, with: registration, token: token, richKey: richKey)
            }
        }
        await withTaskCancellationHandler {
            for task in tasks { await task.value }
        } onCancel: {
            for task in tasks { task.cancel() }
        }
    }

    @ObservationIgnored private var engineStage: Stage?
    /// P0-2: how often a busy engine is asked again before the occurrence
    /// is left unresolved (its source stays; a later load asks again).
    static let maximumBusyRetries = 8

    private func renderGroup(_ items: [SemanticRichOccurrence],
        with registration: MarkdownArtworkEngineRegistration, token: UUID, richKey: RichKey) async {
        for occurrence in items {
            if stale(token) { return }
            guard let stage = engineStage, stage.token == token else { return }
            guard let request = artworkRequest(occurrence, stage: stage) else {
                record(occurrence, .failed(occurrence.source, "Rich artifact request exceeds the admitted profile."),
                    stage: stage, richKey: richKey)
                continue
            }
            renderRequests += 1
            let resolution: NativeRichResolution
            do {
                let art = try await renderRetryingBusy(request, with: registration, token: token)
                if stale(token) { return }
                guard art.request == request else { throw RichArtifactError.invalidArtwork }
                if request.content.kind.placement.contains(.inline), art.inlineMetrics == nil {
                    throw RichArtifactError.invalidInlineMetrics
                }
                let retained = (rich?.value ?? [:]).values.reduce(0) { total, value in
                    if case .ready(let art) = value { return total + art.pdf.count }
                    return total
                }
                resolution = retained + art.pdf.count <= NativeSemanticRichArtwork.maximumArtworkBytes
                    ? .ready(art) : .failed(occurrence.source, "Document artwork budget exceeded.")
            } catch RichArtifactError.busy {
                // Never a failure: the readable source stays, and the next
                // load asks again.
                if stale(token) { return }
                pendingBusy = true
                continue
            } catch {
                if stale(token) || error is CancellationError { return }
                resolution = .failed(occurrence.source, String(String(describing: error).prefix(500)))
            }
            guard record(occurrence, resolution, stage: stage, richKey: richKey) else { return }
        }
    }

    /// P0-2: `RichArtifactError.busy` is retried with a short backoff.
    private func renderRetryingBusy(_ request: RichArtifactRequest,
        with registration: MarkdownArtworkEngineRegistration, token: UUID) async throws -> NativeRichPDF {
        var attempt = 0
        while true {
            do {
                return try await engines.render(request, with: registration)
            } catch RichArtifactError.busy where attempt < Self.maximumBusyRetries {
                attempt += 1
                busyRetries += 1
                try await Task.sleep(for: .milliseconds(20 * attempt))
                if stale(token) { throw CancellationError() }
            }
        }
    }

    /// Performance review P0-5: an arriving artwork no longer publishes (and
    /// lays out) on its own. Results that arrive in the same main-actor turn
    /// share one publication; `finish` flushes the last one before it returns.
    @discardableResult
    private func record(_ occurrence: SemanticRichOccurrence, _ resolution: NativeRichResolution,
        stage: Stage, richKey: RichKey) -> Bool {
        guard rich?.key == richKey else { return false }
        rich?.value[occurrence.id] = resolution
        schedulePublish(stage)
        return true
    }

    @ObservationIgnored private var pendingPublish: Stage?
    @ObservationIgnored private(set) var coalescedPublications = 0

    private func schedulePublish(_ stage: Stage) {
        if pendingPublish != nil { coalescedPublications += 1 }
        let scheduled = pendingPublish != nil
        pendingPublish = stage
        guard !scheduled else { return }
        Task { @MainActor [weak self] in self?.flushPublish() }
    }

    /// Publishes a scheduled presentation of the current generation, if any.
    private func flushPublish() {
        guard let stage = pendingPublish else { return }
        pendingPublish = nil
        guard generation == stage.token else { return }
        _ = publish(stage)
    }
}

enum NativeSemanticSessionFailure: Error, CustomStringConvertible {
    case compositionRefused, preparationRefused, blockOutsideDocument

    var description: String {
        switch self {
        case .blockOutsideDocument: "The block is not a top-level block of this prepared document."
        case .compositionRefused: "The semantic composition refused this document and style."
        case .preparationRefused: "The native semantic preparation refused this width or binding set."
        }
    }
}
