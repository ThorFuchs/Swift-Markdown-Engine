// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// NR10.5 R3: one artwork engine's registration. It holds a factory, never
/// an instance: the engine is created only when a document first needs one
/// of its kinds.
public struct MarkdownArtworkEngineRegistration: Sendable {
    /// Stable engine identity, for example `swift-math-engine-0.1/pdf-1`.
    /// Part of every cached result's key; change it whenever the engine's
    /// output for the same request can change.
    public let identity: String
    /// The content kinds this engine renders.
    public let kinds: Set<SpecialContentKind>
    /// Requests the engine runs at once (1 to 8).
    public let concurrencyLimit: Int
    let make: @MainActor @Sendable () throws -> any NativeRichArtifactProvider

    /// Returns nil for an empty or over-long identity (1 to 256 UTF-8 bytes),
    /// no kinds, or a concurrency limit outside 1 to 8.
    public init?(identity: String, kinds: Set<SpecialContentKind>, concurrencyLimit: Int = 1,
                 make: @escaping @MainActor @Sendable () throws -> any NativeRichArtifactProvider) {
        guard (1...256).contains(identity.utf8.count), !kinds.isEmpty,
              (1...8).contains(concurrencyLimit) else { return nil }
        self.identity = identity
        self.kinds = kinds
        self.concurrencyLimit = concurrencyLimit
        self.make = make
    }
}

/// NR10.5 R3: why a catalog refuses a registration.
public enum MarkdownEngineCatalogError: Error, Equatable, Sendable {
    /// Another registration has the same engine identity.
    case duplicateIdentity(String)
    /// Another engine already renders this kind.
    case kindClaimedTwice(SpecialContentKind)
    /// The catalog already has an annotation engine.
    case annotationClaimedTwice
}

/// NR10.5 R3: immutable map from content kind to artwork engine factory.
/// Each kind has at most one engine and each identity one registration.
public struct MarkdownEngineCatalog: Sendable, Equatable {
    /// No engines: special content keeps its readable source.
    public static let none = MarkdownEngineCatalog()

    package private(set) var artworkEngines: [MarkdownArtworkEngineRegistration] = []
    /// NR10.5 R4: at most one annotation engine (code highlighting).
    package private(set) var annotationEngine: MarkdownAnnotationEngineRegistration?

    public init() {}

    /// A catalog that also holds `registration`.
    public func adding(_ registration: MarkdownArtworkEngineRegistration)
        throws(MarkdownEngineCatalogError) -> MarkdownEngineCatalog {
        guard !artworkEngines.contains(where: { $0.identity == registration.identity }),
              annotationEngine?.identity != registration.identity else {
            throw .duplicateIdentity(registration.identity)
        }
        for kind in registration.kinds.sorted(by: { $0.id < $1.id })
            where artworkEngines.contains(where: { $0.kinds.contains(kind) }) {
            throw .kindClaimedTwice(kind)
        }
        var copy = self
        copy.artworkEngines.append(registration)
        return copy
    }

    /// NR10.5 R4: a catalog that also holds the annotation engine.
    public func adding(_ registration: MarkdownAnnotationEngineRegistration)
        throws(MarkdownEngineCatalogError) -> MarkdownEngineCatalog {
        guard annotationEngine == nil else { throw .annotationClaimedTwice }
        guard !artworkEngines.contains(where: { $0.identity == registration.identity }) else {
            throw .duplicateIdentity(registration.identity)
        }
        var copy = self
        copy.annotationEngine = registration
        return copy
    }

    package var isEmpty: Bool { artworkEngines.isEmpty }

    package func artworkEngine(for kind: SpecialContentKind) -> MarkdownArtworkEngineRegistration? {
        artworkEngines.first { $0.kinds.contains(kind) }
    }

    /// Registrations compare by identity, kinds and limit; equal identities
    /// stand for the same factory.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.annotationEngine?.identity == rhs.annotationEngine?.identity &&
        lhs.artworkEngines.map { [$0.identity, $0.kinds.map(\.id).sorted().joined(separator: ","),
                                  String($0.concurrencyLimit)] } ==
            rhs.artworkEngines.map { [$0.identity, $0.kinds.map(\.id).sorted().joined(separator: ","),
                                      String($0.concurrencyLimit)] }
    }
}

private struct MarkdownEngineCatalogKey: EnvironmentKey {
    static let defaultValue = MarkdownEngineCatalog.none
}

extension EnvironmentValues {
    var markdownEngineCatalog: MarkdownEngineCatalog {
        get { self[MarkdownEngineCatalogKey.self] }
        set { self[MarkdownEngineCatalogKey.self] = newValue }
    }
}

extension View {
    /// NR10.5 R3: the artwork engines the Markdown views below may use for
    /// admitted special content. Engines start lazily, once per process and
    /// identity, when a document first contains one of their kinds, and are
    /// released when no view uses them. Kinds without an engine keep their
    /// readable source. An explicit `NativeRichMarkdownView` provider takes
    /// precedence over the catalog.
    public func markdownEngineCatalog(_ catalog: MarkdownEngineCatalog) -> some View {
        environment(\.markdownEngineCatalog, catalog)
    }
}

/// NR10.5 R3: process-wide, lazy owner of engine instances and their shared
/// results. One instance per engine identity, created on its first request
/// and released when no lease holds it and no request runs; results are
/// cached by engine identity and exact request across documents and views,
/// and concurrent identical requests share one render.
@MainActor
package final class MarkdownEngineHost {
    package static let shared = MarkdownEngineHost()
    package static let maximumCachedArtworks = 512
    package static let maximumCachedBytes = 64 * 1024 * 1024

    private final class Instance {
        let engine: any NativeRichArtifactProvider
        var active = 0
        var waiters: [CheckedContinuation<Void, Never>] = []
        init(engine: any NativeRichArtifactProvider) { self.engine = engine }
    }
    private struct Key: Hashable { let identity: String; let request: RichArtifactRequest }

    private var instances: [String: Instance] = [:]
    private var leases: [String: Int] = [:]
    private var cache = LRUMap<Key, NativeRichPDF>()
    private var cachedBytes = 0
    private var inFlight: [Key: Task<NativeRichPDF, any Error>] = [:]

    package private(set) var creations = 0
    package private(set) var renders = 0
    package private(set) var cacheHits = 0

    // NR10.5 R4: annotation engines and their shared analyses.
    private final class Annotator {
        let engine: any CodeHighlightProvider
        var active = 0
        init(engine: any CodeHighlightProvider) { self.engine = engine }
    }
    private struct AnalysisKey: Hashable { let identity: String; let revision: UUID }
    private var annotators: [String: Annotator] = [:]
    private var analyses: [(key: AnalysisKey, value: PreparedCodeHighlights)] = []
    private var analysesInFlight: [AnalysisKey: Task<PreparedCodeHighlights, any Error>] = [:]
    package static let maximumCachedAnalyses = 16
    package private(set) var annotationCreations = 0
    package private(set) var analysisRuns = 0

    package init() {}

    // MARK: 0.2.0 host-supplied providers (P0-1, P0-2, P0-4)

    private struct ObjectIdentity {
        weak var object: AnyObject?
        let identity: String
    }
    private var objectIdentities: [ObjectIdentifier: ObjectIdentity] = [:]

    /// A stable identity for a host-supplied object: its declared identity,
    /// or a fresh instance identity that lives as long as the object. A
    /// reused memory address never inherits a released object's identity.
    package func identity(of object: AnyObject, declared: String?) -> String {
        if let declared, !declared.isEmpty {
            if declared.utf8.count <= 200 { return "declared:" + declared }
            var encoder = ContentRevisionEncoder()
            encoder.append(bytes: Array(declared.utf8))
            return "declared-sha256:" + encoder.digest.map { String(format: "%02x", $0) }.joined()
        }
        let key = ObjectIdentifier(object)
        if let entry = objectIdentities[key], entry.object === object { return entry.identity }
        if objectIdentities.count >= 64 { objectIdentities = objectIdentities.filter { $0.value.object != nil } }
        let identity = "instance:" + UUID().uuidString
        objectIdentities[key] = .init(object: object, identity: identity)
        return identity
    }

    /// P0-1/P0-2: an explicit provider runs through this host like a catalog
    /// engine: content-keyed shared results, coalesced in-flight requests,
    /// one request at a time.
    package func registration(for provider: any NativeRichArtifactProvider) -> MarkdownArtworkEngineRegistration {
        let handle = NativeRichProviderHandle(provider)
        let identity = identity(of: provider, declared: provider.artworkIdentity)
        return MarkdownArtworkEngineRegistration(identity: identity,
            kinds: [.mathInline, .mathDisplay, .mermaid]) { handle.provider }!
    }

    /// P0-2: a cached result for exactly this engine and request, without
    /// suspending, so a presentation binds it in the update that shows it.
    package func cachedArtwork(_ request: RichArtifactRequest, identity: String) -> NativeRichPDF? {
        let key = Key(identity: identity, request: request)
        guard let art = cache.value(for: key) else { return nil }
        cacheHits += 1
        return art
    }

    /// P0-4: highlight runs per code block, keyed by annotation engine (or
    /// provider) identity, language and exact source bytes; shared by every
    /// view and revision.
    private struct CodeKey: Hashable { let identity: String; let language: String; let source: [UInt8] }
    private var codeRuns = LRUMap<CodeKey, [PreparedCodeRun]>()
    package static let maximumCachedCodeBlocks = 512
    package private(set) var codeBlockAnalyses = 0

    package func cachedCodeRuns(identity: String, input: CodeHighlightInput) -> [PreparedCodeRun]? {
        let key = CodeKey(identity: identity, language: input.language, source: Array(input.source.utf8))
        return codeRuns.value(for: key)
    }

    private func storeCodeRuns(identity: String, input: CodeHighlightInput, runs: [PreparedCodeRun]) {
        let key = CodeKey(identity: identity, language: input.language, source: Array(input.source.utf8))
        codeRuns.set(runs, for: key)
        if codeRuns.count > Self.maximumCachedCodeBlocks { codeRuns.removeOldest() }
    }

    /// P0-4: block-scoped analysis. Cached code blocks are reused as they
    /// are; the rest of the block is analysed once and cached per code
    /// block. `display` is the document reduced to the block.
    package func analyzeBlock(_ display: PreparedDisplayDocument, identity: String,
        analyze: @MainActor (PreparedDisplayDocument) async throws -> PreparedCodeHighlights)
        async throws -> PreparedCodeHighlights {
        let inputs = CodeHighlightInput.collect(display)
        if let cached = cachedHighlights(display, identity: identity, inputs: inputs) { return cached }
        codeBlockAnalyses += 1
        let fresh = try await analyze(display)
        guard fresh.revision == display.revision else { return fresh }
        for input in inputs {
            if let value = fresh.highlight(for: input) {
                storeCodeRuns(identity: identity, input: input, runs: value.runs)
            }
        }
        return fresh
    }

    /// Every analysable input of `display` is cached: the analysis is
    /// assembled without suspending. Nil when any input is missing.
    package func cachedHighlights(_ display: PreparedDisplayDocument, identity: String,
        inputs: [CodeHighlightInput]? = nil) -> PreparedCodeHighlights? {
        let inputs = inputs ?? CodeHighlightInput.collect(display)
        var results: [PreparedNodeID: CodeHighlightDisposition] = [:]
        var bytes = 0
        for input in inputs {
            guard let runs = cachedCodeRuns(identity: identity, input: input) else { return nil }
            results[input.id] = .ready(.init(id: input.id, source: input.source, language: input.language,
                runs: runs))
            bytes += input.source.utf8.count
        }
        return .init(revision: display.revision, results: results, attempts: results.count,
            analyzedBytes: bytes)
    }

    /// The annotation engine of `registration`, created on first use.
    package func annotationEngine(for registration: MarkdownAnnotationEngineRegistration) throws
        -> any CodeHighlightProvider {
        if let existing = annotators[registration.identity] { return existing.engine }
        let annotator = Annotator(engine: try registration.make())
        annotators[registration.identity] = annotator
        annotationCreations += 1
        return annotator.engine
    }

    /// Identities of the engine instances alive now.
    package var liveEngines: Set<String> { Set(instances.keys).union(annotators.keys) }

    /// NR10.5 R4: one analysis per engine identity and content revision,
    /// shared by every view of the document; concurrent requests share one run.
    package func analyze(_ display: PreparedDisplayDocument,
        with registration: MarkdownAnnotationEngineRegistration) async throws -> PreparedCodeHighlights {
        let key = AnalysisKey(identity: registration.identity, revision: display.revision)
        if let index = analyses.firstIndex(where: { $0.key == key }) {
            let entry = analyses.remove(at: index)
            analyses.append(entry)
            cacheHits += 1
            return entry.value
        }
        if let running = analysesInFlight[key] {
            cacheHits += 1
            return try await running.value
        }
        let task = Task { @MainActor in try await self.performAnalysis(display, with: registration) }
        analysesInFlight[key] = task
        defer { analysesInFlight[key] = nil }
        let value = try await task.value
        analyses.append((key, value))
        if analyses.count > Self.maximumCachedAnalyses { analyses.removeFirst() }
        return value
    }

    private func performAnalysis(_ display: PreparedDisplayDocument,
        with registration: MarkdownAnnotationEngineRegistration) async throws -> PreparedCodeHighlights {
        let identity = registration.identity
        let annotator: Annotator
        if let existing = annotators[identity] {
            annotator = existing
        } else {
            annotator = Annotator(engine: try registration.make())
            annotators[identity] = annotator
            annotationCreations += 1
        }
        annotator.active += 1
        defer {
            annotator.active -= 1
            releaseIfIdle(identity)
        }
        analysisRuns += 1
        return try await annotator.engine.prepare(display)
    }

    /// A user of `identity`'s engine. Taking a lease creates nothing.
    package func lease(_ identity: String) -> MarkdownEngineLease {
        leases[identity, default: 0] += 1
        return MarkdownEngineLease(host: self, identity: identity)
    }

    fileprivate func endLease(_ identity: String) {
        guard let count = leases[identity] else { return }
        if count <= 1 { leases[identity] = nil } else { leases[identity] = count - 1 }
        releaseIfIdle(identity)
    }

    package func render(_ request: RichArtifactRequest,
        with registration: MarkdownArtworkEngineRegistration) async throws -> NativeRichPDF {
        let key = Key(identity: registration.identity, request: request)
        if let art = cache.value(for: key) {
            cacheHits += 1
            return art
        }
        if let running = inFlight[key] {
            cacheHits += 1
            return try await running.value
        }
        let task = Task { @MainActor in try await self.perform(request, with: registration) }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let art = try await task.value
        store(art, for: key)
        return art
    }

    private func perform(_ request: RichArtifactRequest,
        with registration: MarkdownArtworkEngineRegistration) async throws -> NativeRichPDF {
        let identity = registration.identity
        let instance: Instance
        if let existing = instances[identity] {
            instance = existing
        } else {
            instance = Instance(engine: try registration.make())
            instances[identity] = instance
            creations += 1
        }
        // Per-engine concurrency limit; a finished request hands its slot on.
        if instance.active < registration.concurrencyLimit {
            instance.active += 1
        } else {
            await withCheckedContinuation { instance.waiters.append($0) }
        }
        defer {
            if instance.waiters.isEmpty {
                instance.active -= 1
                releaseIfIdle(identity)
            } else {
                instance.waiters.removeFirst().resume()
            }
        }
        renders += 1
        return try await instance.engine.render(request)
    }

    private func releaseIfIdle(_ identity: String) {
        guard leases[identity] == nil else { return }
        if let instance = instances[identity], instance.active == 0, instance.waiters.isEmpty {
            instances[identity] = nil
        }
        if let annotator = annotators[identity], annotator.active == 0 {
            annotators[identity] = nil
        }
    }

    private func store(_ art: NativeRichPDF, for key: Key) {
        // Only artwork for exactly this request is shared (0.2.0, P0-2): a
        // provider answering another size or ink is never cached.
        guard art.request == key.request, art.pdf.count <= Self.maximumCachedBytes,
              !cache.contains(key) else { return }
        cache.set(art, for: key)
        cachedBytes += art.pdf.count
        while cache.count > Self.maximumCachedArtworks || cachedBytes > Self.maximumCachedBytes,
              let evicted = cache.removeOldest() {
            cachedBytes -= evicted.value.pdf.count
        }
    }
}

/// NR10.5 R3: keeps an engine eligible to live; released on deinit.
package final class MarkdownEngineLease: Sendable {
    private let host: MarkdownEngineHost
    package let identity: String

    fileprivate init(host: MarkdownEngineHost, identity: String) {
        self.host = host
        self.identity = identity
    }

    deinit {
        let host = host, identity = identity
        Task { @MainActor in host.endLease(identity) }
    }
}
