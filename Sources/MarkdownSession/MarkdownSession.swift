// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics
import SwiftGFM

/// A source edit in original byte coordinates, against a base revision.
public struct SourceEdit: Sendable, Hashable {
    /// The revision the edit was made against.
    public let base: DocumentRevision
    /// Original byte range to replace.
    public let range: Range<Int>
    /// Replacement text.
    public let replacement: String

    /// Creates an edit.
    public init(base: DocumentRevision, range: Range<Int>, replacement: String) {
        self.base = base
        self.range = range
        self.replacement = replacement
    }
}

/// Why an edit or stream step was refused. The session is unchanged.
public enum SessionError: Error, Sendable, Hashable {
    /// The edit's base is not the current revision.
    case staleBase(expected: DocumentRevision, actual: DocumentRevision)
    /// The range is outside the source or splits a UTF-8 scalar.
    case invalidRange
    /// The stream was already finished, or editing started before it finished.
    case streamState(String)
    /// The bytes are not UTF-8.
    case invalidUTF8(offset: Int)
    /// The source could not be read.
    case snapshot(SnapshotError)
    /// A structural edit named blocks that are not a contiguous run of the
    /// current revision, or a target inside the moved run.
    case invalidBlocks
    /// The calling task was cancelled before a stream step took effect.
    /// The stream is closed and the session is back at ``MarkdownSession/confirmed``.
    case cancelled
}

/// A structural edit on whole top-level blocks, by identity. The session
/// writes the bytes itself, keeps every byte outside the affected blocks
/// and gives every block its identity from the intent: moved blocks keep
/// theirs, copies are new (Docs/BlockEditorSession.md, gap 1a).
public enum StructuralEdit: Sendable, Hashable {
    /// Moves a contiguous run of blocks before `before`, or to the end when
    /// nil. Separators stay where they are; the bodies change places.
    case move([BlockID], before: BlockID?)
    /// Inserts a copy of a contiguous run right after it.
    case duplicate([BlockID])
    /// Removes a contiguous run with one separator.
    case delete([BlockID])
    /// Inserts Markdown as new blocks after `after`, or at the start when nil.
    case insert(String, after: BlockID?)
}

/// How blocks changed between two revisions.
public struct BlockDelta: Sendable, Hashable {
    /// The new revision.
    public let revision: DocumentRevision
    /// Blocks that did not exist before.
    public let inserted: [BlockID]
    /// Blocks that no longer exist.
    public let removed: [BlockID]
    /// Blocks whose content changed: their bytes, or what their equal bytes
    /// resolve to (a link reference, footnote number, heading anchor or
    /// math macro defined elsewhere).
    public let changed: [BlockID]
    /// Blocks that kept identity and content.
    public let unchanged: [BlockID]
    /// Blocks that kept identity but changed their position relative to
    /// the others: the fewest such blocks, so moving a section past its
    /// sibling lists one of the two sections. A moved block can also be
    /// in ``changed``. The new order is the snapshot's block order.
    public let moved: [BlockID]
    /// Blocks whose source may still grow because the stream is open.
    public let provisional: [BlockID]
    /// Render requests cancelled because their occurrence changed.
    public let cancelledRequests: [RenderTicket]
    /// Whether the change was handled by a fresh full parse. The session
    /// always parses the whole source; untouched blocks keep identities and
    /// cached artwork.
    public let fullParse: Bool
}

/// A render request handed to a host. The host renders and delivers the
/// result with ``MarkdownSession/deliver(_:for:)``.
public struct RenderTicket: Sendable, Hashable {
    /// Unique request identity within the session.
    public let request: UInt64
    /// The occurrence as of the revision the request was made.
    public let occurrence: OccurrenceID
    /// The job to run.
    public let job: ArtifactJob
}

/// Outcome of a delivery.
public enum DeliveryOutcome: Sendable, Hashable {
    /// Bound to the current occurrence(s) and cached.
    case accepted([OccurrenceID])
    /// Refused because the request was superseded by an edit or a newer request.
    case rejectedStale(String)
}

/// What a lazy reader does with each block.
public struct LazyBlockPlan: Sendable {
    /// What to do with one block.
    public enum Action: Sendable, Hashable {
        /// Render now: visible.
        case render
        /// Render ahead: within the bounded prefetch.
        case prefetch
        /// Only reserve space with the descriptor's estimate.
        case placeholder
        /// Show editable source: the active block.
        case source(String)
    }

    /// The revision planned.
    public let revision: DocumentRevision
    /// Every block with its action, in order.
    public let blocks: [(descriptor: BlockDescriptor, action: Action)]
    /// Render jobs needed now (visible first, then prefetch), deduplicated
    /// and without jobs whose result is cached.
    public let jobs: [ArtifactJob]
}

/// How often an open stream reads a new preview. Every preview is a full
/// parse of the bytes received so far (Swift-GFM parses one complete
/// buffer per call); ``MarkdownSession/finish()`` always reads the whole
/// input once more, so the confirmed revision does not depend on this.
public enum StreamUpdates: Sendable, Hashable {
    /// A preview after every chunk that completes a scalar.
    case everyChunk
    /// An early preview at the first complete scalar, then a new one only
    /// when the bytes received since the last preview reach `growth` times
    /// the bytes that preview read. With growth 1 the parsed bytes stay
    /// below about three times the input, whatever the chunk size.
    case batched(growth: Double)
}

/// The interactive path: one evolving document for a reader or block editor.
///
/// The session owns revisions, block identities, stream buffering and the
/// validity of render results. It never parses in a view: hosts call it from
/// their own tasks and render jobs themselves or through providers.
///
/// ## Switching to a new streamed input
///
/// A stream is a transaction over the session's input. ``beginStream()``
/// leaves the confirmed revision N in ``confirmed`` and starts a new input
/// that has no preview yet: ``snapshot``, ``freeze()`` and ``blockPlan(visible:prefetch:)``
/// return nil, and every outstanding render request of N is cancelled. The
/// first complete UTF-8 scalar gives a provisional preview at a new revision
/// (``DocumentSnapshot/isProvisional``); strict publication refuses it. Only
/// a successful ``finish()`` confirms the new input. A malformed byte, an
/// incomplete scalar at the end, a failed read, ``cancelStream()`` or a
/// cancelled calling task closes the stream and restores N, still labelled
/// with N's revision; ``beginStream()`` during a stream restarts it.
///
/// The session never hands out N as the new input. A build of N that the
/// host froze before ``beginStream()`` stays valid: a ``DocumentSnapshot``
/// is an immutable value.
public actor MarkdownSession {
    public nonisolated let profile: MarkdownParseProfile
    public nonisolated let options: SemanticOptions
    public nonisolated let counters: EngineCounters
    /// How often an open stream reads a new preview.
    public nonisolated let streamUpdates: StreamUpdates
    public private(set) var parameters: RenderParameters
    private let providers: [any ArtifactProvider]
    private let mathContext: (any MathContextProvider)?

    /// The current snapshot: the confirmed revision, or while a stream is
    /// open the provisional preview of the new input, nil until its first
    /// complete scalar.
    public private(set) var snapshot: DocumentSnapshot?
    /// The last revision confirmed by ``open(_:)``, an edit or a successful
    /// ``finish()``. An open stream does not change it.
    public private(set) var confirmed: DocumentSnapshot?
    /// The current plan of rich occurrences.
    public private(set) var plan: ArtifactPlan?
    /// The block shown as editable source, if any.
    public private(set) var activeBlock: BlockID?
    /// Whether the stream is still open.
    public private(set) var isStreaming = false

    private var bytes: [UInt8] = []
    private var pending: [UInt8] = []
    private var revisionNumber = 0
    private var nextRequest: UInt64 = 1
    private var outstanding: [UInt64: RenderTicket] = [:]
    private var cache: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] = [:]
    /// The last native preparation, reused block by block on the next one.
    var nativeCache: NativePreparation?

    /// Creates an empty session.
    public init(
        profile: MarkdownParseProfile = .viewMarkdownV1, options: SemanticOptions = .standard,
        parameters: RenderParameters = RenderParameters(), providers: [any ArtifactProvider] = [],
        mathContext: (any MathContextProvider)? = nil, counters: EngineCounters = EngineCounters(),
        streamUpdates: StreamUpdates = .everyChunk
    ) {
        self.streamUpdates = streamUpdates
        self.profile = profile
        self.options = options
        self.parameters = parameters
        self.providers = providers
        self.mathContext = mathContext
        self.counters = counters
    }

    // MARK: Opening and streaming

    /// Opens a complete document.
    @discardableResult
    public func open(_ source: SourceText) throws(SessionError) -> BlockDelta {
        bytes = source.bytes
        pending = []
        isStreaming = false
        return try commit(SourceText(validated: bytes), provisionalTail: false)
    }

    /// Starts a new, empty input, or restarts an open stream. The confirmed
    /// revision stays in ``confirmed``; there is no preview until the first
    /// complete scalar.
    /// - Returns: The render requests cancelled because they belong to the
    ///   previous input.
    @discardableResult
    public func beginStream() -> [RenderTicket] {
        let cancelled = outstanding.values.sorted { $0.request < $1.request }
        outstanding = [:]
        bytes = []
        pending = []
        snapshot = nil
        plan = nil
        activeBlock = nil
        isStreaming = true
        return cancelled
    }

    /// Appends stream bytes. Complete UTF-8 scalars are committed as a
    /// provisional preview, as often as ``streamUpdates`` allows (nil when
    /// no new preview was read); an incomplete trailing sequence waits for
    /// the next chunk. A malformed byte or a cancelled task closes the stream
    /// and restores ``confirmed``.
    @discardableResult
    public func append(_ chunk: [UInt8]) throws(SessionError) -> BlockDelta? {
        guard isStreaming else { throw .streamState("append outside a stream") }
        guard !Task.isCancelled else {
            abortStream()
            throw .cancelled
        }
        let buffered = pending + chunk
        var complete = 0
        var index = 0
        while index < buffered.count {
            switch UTF8Prefix.sequenceLength(buffered, at: index) {
            case .complete(let length):
                index += length
                complete = index
            case .incomplete:
                index = buffered.count
            case .invalid:
                let offset = bytes.count + index
                abortStream()
                throw .invalidUTF8(offset: offset)
            }
        }
        pending = Array(buffered[complete...])
        guard complete > 0 else { return nil }
        bytes += buffered[..<complete]
        if case .batched(let growth) = streamUpdates, let preview = snapshot {
            let read = preview.source.bytes.count
            guard Double(bytes.count - read) >= growth * Double(max(read, 1)) else { return nil }
        }
        return try streamCommit(provisionalTail: true)
    }

    /// Ends the stream and confirms the new input; the last block is no
    /// longer provisional. On failure the stream is closed and
    /// ``confirmed`` is restored.
    @discardableResult
    public func finish() throws(SessionError) -> BlockDelta {
        guard isStreaming else { throw .streamState("finish outside a stream") }
        guard !Task.isCancelled else {
            abortStream()
            throw .cancelled
        }
        guard pending.isEmpty else {
            let offset = bytes.count
            abortStream()
            throw .invalidUTF8(offset: offset)
        }
        let delta = try streamCommit(provisionalTail: false)
        isStreaming = false
        return delta
    }

    /// Closes an open stream without confirming it and restores
    /// ``confirmed``.
    /// - Returns: The change from the preview back to the confirmed
    ///   revision, or nil when no stream was open or nothing was confirmed.
    @discardableResult
    public func cancelStream() -> BlockDelta? {
        guard isStreaming else { return nil }
        return abortStream()
    }

    // MARK: Editing

    /// Applies an edit made against the current revision.
    @discardableResult
    public func apply(_ edit: SourceEdit) throws(SessionError) -> BlockDelta {
        guard !isStreaming else { throw .streamState("edit while streaming") }
        guard let snapshot else { throw .streamState("edit before open") }
        guard edit.base == snapshot.revision else {
            throw .staleBase(expected: snapshot.revision, actual: edit.base)
        }
        let source = snapshot.source
        guard edit.range.lowerBound >= 0, edit.range.upperBound <= source.bytes.count,
            source.isScalarBoundary(edit.range.lowerBound), source.isScalarBoundary(edit.range.upperBound)
        else { throw .invalidRange }
        var updated = source.bytes
        updated.replaceSubrange(edit.range, with: Array(edit.replacement.utf8))
        bytes = updated
        return try commit(SourceText(validated: updated), provisionalTail: false)
    }

    /// Applies a structural edit made against the current revision.
    @discardableResult
    public func apply(_ edit: StructuralEdit, base: DocumentRevision) throws(SessionError) -> BlockDelta {
        guard !isStreaming else { throw .streamState("edit while streaming") }
        guard let snapshot else { throw .streamState("edit before open") }
        guard base == snapshot.revision else { throw .staleBase(expected: snapshot.revision, actual: base) }
        let layout = BlockLayout(snapshot)
        guard let (updated, expected) = layout.apply(edit) else { throw .invalidBlocks }
        bytes = updated
        return try commit(SourceText(validated: updated), provisionalTail: false, expectedOrder: expected)
    }

    /// Runs an edit and what must succeed with it. When either throws, the
    /// revision from before is current again, with its number and identities.
    func undoingOnFailure<Value>(_ body: () throws -> Value) throws -> Value {
        let before = snapshot
        let active = activeBlock
        do {
            return try body()
        } catch {
            if let before, before.revision != snapshot?.revision {
                bytes = before.source.bytes
                install(before, provisionalTail: false)
                activeBlock = active
            }
            throw error
        }
    }

    /// Shows a block as editable source, or none.
    public func activate(_ block: BlockID?) { activeBlock = block }

    /// The original source of a block.
    public func source(of block: BlockID) -> String? {
        guard let snapshot, let descriptor = snapshot.block(block),
            let slice = snapshot.source.originalBytes(in: descriptor.span)
        else { return nil }
        return String(decoding: slice, as: UTF8.self)
    }

    // MARK: Layout

    /// Changes presentation inputs without reading the source again.
    /// - Returns: Occurrences whose artwork must be redrawn.
    public func setParameters(_ parameters: RenderParameters) -> [OccurrenceID] {
        guard let snapshot, let old = plan else {
            self.parameters = parameters
            return []
        }
        self.parameters = parameters
        let new = makePlan(snapshot)
        plan = new
        return snapshot.occurrences.compactMap { occurrence in
            old.keys[occurrence.id] != new.keys[occurrence.id] ? occurrence.id : nil
        }
    }

    /// A lazy plan: render the visible blocks, prefetch a bounded number
    /// after them, reserve space for the rest.
    public func blockPlan(visible: Range<Int>, prefetch: Int) -> LazyBlockPlan? {
        guard let snapshot, let plan else { return nil }
        var result: [(BlockDescriptor, LazyBlockPlan.Action)] = []
        var visibleJobs: [ArtifactJob] = []
        var prefetchJobs: [ArtifactJob] = []
        var seen = Set<RenderKey>()
        let prefetchRange = visible.upperBound..<(visible.upperBound + max(0, prefetch))
        var start = 0
        for descriptor in snapshot.blocks {
            let occurrences = snapshot.occurrences[start..<(start + descriptor.occurrenceCount)]
            start += descriptor.occurrenceCount
            let action: LazyBlockPlan.Action
            if descriptor.id == activeBlock, let text = source(of: descriptor.id) {
                action = .source(text)
            } else if visible.contains(descriptor.index) {
                action = .render
            } else if prefetchRange.contains(descriptor.index) {
                action = .prefetch
            } else {
                action = .placeholder
            }
            result.append((descriptor, action))
            guard action == .render || action == .prefetch else { continue }
            for occurrence in occurrences {
                guard let key = plan.keys[occurrence.id], cache[key] == nil, seen.insert(key).inserted,
                    let entry = plan.entry(key)
                else { continue }
                if action == .render { visibleJobs.append(entry.job) } else { prefetchJobs.append(entry.job) }
            }
        }
        return LazyBlockPlan(revision: snapshot.revision, blocks: result, jobs: visibleJobs + prefetchJobs)
    }

    // MARK: Rendering

    /// Requests a render for an occurrence of the current revision.
    /// Returns nil when the result is cached or the occurrence has no artwork.
    public func requestRender(_ occurrence: OccurrenceID) -> RenderTicket? {
        guard let snapshot, occurrence.revision == snapshot.revision, let plan, let key = plan.keys[occurrence],
            cache[key] == nil, let entry = plan.entry(key)
        else {
            if let key = plan?.keys[occurrence], cache[key] != nil { counters.record(.renderCacheHit) }
            return nil
        }
        let ticket = RenderTicket(request: nextRequest, occurrence: occurrence, job: entry.job)
        nextRequest += 1
        outstanding[ticket.request] = ticket
        return ticket
    }

    /// Renders a ticket with the session's providers. Convenience for hosts
    /// that do not schedule providers themselves.
    public nonisolated func run(_ ticket: RenderTicket, providers: [any ArtifactProvider]) async -> Result<
        RenderedArtifact, ArtifactFailure
    > {
        guard let provider = providers.first(where: { $0.accepts(ticket.job.kind) }) else {
            return .failure(.missingCapability("No provider renders \(ticket.job.kind.name)."))
        }
        counters.record(.render)
        do throws(ArtifactFailure) {
            return .success(try await provider.render(ticket.job))
        } catch {
            return .failure(error)
        }
    }

    /// Delivers a render result. Results of superseded requests are refused
    /// by request identity; accepted results are cached by render key.
    public func deliver(_ result: Result<RenderedArtifact, ArtifactFailure>, for ticket: RenderTicket)
        -> DeliveryOutcome
    {
        guard let current = outstanding.removeValue(forKey: ticket.request), current.job.key == ticket.job.key else {
            counters.record(.staleResultRejected)
            return .rejectedStale("request \(ticket.request) for \(ticket.occurrence) was superseded")
        }
        guard let snapshot, let plan else {
            counters.record(.staleResultRejected)
            return .rejectedStale("no document")
        }
        let bound = plan.entry(current.job.key)?.occurrences ?? []
        guard !bound.isEmpty else {
            counters.record(.staleResultRejected)
            return .rejectedStale("no occurrence of \(snapshot.revision) needs this result")
        }
        cache[current.job.key] = result
        return .accepted(bound)
    }

    /// The cached result for an occurrence of the current revision.
    public func result(for occurrence: OccurrenceID) -> Result<RenderedArtifact, ArtifactFailure>? {
        plan?.keys[occurrence].flatMap { cache[$0] }
    }

    /// The current snapshot as an immutable value for a frozen build.
    /// While a stream is open it is the preview of the new input, nil before
    /// its first complete scalar and otherwise ``DocumentSnapshot/isProvisional``:
    /// a preview may use it, strict publication refuses it. It is never the
    /// earlier revision while a stream is open; freeze before
    /// ``beginStream()`` to keep exporting that revision.
    public func freeze() -> DocumentSnapshot? { snapshot }

    // MARK: Internals

    private func makePlan(_ snapshot: DocumentSnapshot) -> ArtifactPlan {
        ArtifactPlan.make(snapshot, providers: providers, parameters: parameters, mathContext: mathContext)
    }

    /// Commits the stream's bytes. The calling task is checked once more
    /// after the read: a cancelled step leaves no trace.
    private func streamCommit(provisionalTail: Bool) throws(SessionError) -> BlockDelta {
        let next: DocumentSnapshot
        do throws(SessionError) {
            next = try read(SourceText(validated: bytes), provisionalTail: provisionalTail, expectedOrder: nil)
        } catch {
            abortStream()
            throw error
        }
        guard !Task.isCancelled else {
            abortStream()
            throw .cancelled
        }
        return install(next, provisionalTail: provisionalTail)
    }

    /// Closes the stream and shows the confirmed revision again.
    @discardableResult
    private func abortStream() -> BlockDelta? {
        isStreaming = false
        pending = []
        guard let confirmed else {
            bytes = []
            snapshot = nil
            plan = nil
            outstanding = [:]
            activeBlock = nil
            return nil
        }
        bytes = confirmed.source.bytes
        return install(confirmed, provisionalTail: false)
    }

    private func commit(
        _ source: SourceText, provisionalTail: Bool, expectedOrder: [BlockID?]? = nil
    ) throws(SessionError) -> BlockDelta {
        install(try read(source, provisionalTail: provisionalTail, expectedOrder: expectedOrder), provisionalTail: provisionalTail)
    }

    /// Reads a new revision. Identities are reconciled with the current
    /// snapshot, or with the confirmed one while a stream has no preview.
    private func read(_ source: SourceText, provisionalTail: Bool, expectedOrder: [BlockID?]?) throws(SessionError)
        -> DocumentSnapshot
    {
        revisionNumber += 1
        do {
            return try DocumentSnapshot.read(
                source, revision: DocumentRevision(revisionNumber), profile: profile, options: options,
                previous: snapshot ?? confirmed, counters: counters, expectedOrder: expectedOrder,
                provisional: provisionalTail)
        } catch {
            revisionNumber -= 1
            throw .snapshot(error)
        }
    }

    /// Makes `next` current and reports the change from the snapshot shown
    /// before, or from the confirmed one while a stream had no preview.
    @discardableResult
    private func install(_ next: DocumentSnapshot, provisionalTail: Bool) -> BlockDelta {
        let shown = snapshot ?? confirmed
        let previous = shown
        let previousPlan = snapshot != nil ? plan : shown.map(makePlan)
        let newPlan = makePlan(next)
        if !next.isProvisional { confirmed = next }

        // Carry outstanding requests whose occurrence slot keeps its key;
        // cancel the rest.
        var cancelled: [RenderTicket] = []
        var carried: [UInt64: RenderTicket] = [:]
        for (request, ticket) in outstanding {
            // The plan has a key for exactly the slots that need artwork.
            let slot = OccurrenceID(
                revision: next.revision, block: ticket.occurrence.block, ordinal: ticket.occurrence.ordinal)
            if newPlan.keys[slot] == ticket.job.key {
                carried[request] = RenderTicket(request: request, occurrence: slot, job: ticket.job)
            } else {
                cancelled.append(ticket)
            }
        }
        outstanding = carried
        snapshot = next
        plan = newPlan
        if let active = activeBlock, next.block(active) == nil { activeBlock = nil }

        let oldBlocks = Dictionary(uniqueKeysWithValues: (previous?.blocks ?? []).map { ($0.id, $0) })
        let newIDs = Set(next.blocks.map(\.id))
        // Equal bytes can mean something else after a distant change: a link
        // reference definition, footnote numbering, a heading anchor or a
        // math macro. Such a block is changed too.
        let oldStarts = Self.occurrenceStarts(previous?.blocks ?? [])
        let newStarts = Self.occurrenceStarts(next.blocks)
        func sameMeaning(_ old: BlockDescriptor, _ new: BlockDescriptor) -> Bool {
            guard let previous, let previousPlan, old.occurrenceCount == new.occurrenceCount else { return false }
            for offset in 0..<new.occurrenceCount {
                let before = previous.occurrences[oldStarts[old.index] + offset]
                let after = next.occurrences[newStarts[new.index] + offset]
                guard before.kind == after.kind, before.payload == after.payload,
                    previousPlan.keys[before.id] == newPlan.keys[after.id]
                else { return false }
            }
            return true
        }
        var inserted: [BlockID] = []
        var changed: [BlockID] = []
        var unchanged: [BlockID] = []
        for block in next.blocks {
            if let old = oldBlocks[block.id] {
                if old.contentDigest == block.contentDigest, sameMeaning(old, block) {
                    unchanged.append(block.id)
                } else {
                    changed.append(block.id)
                }
            } else {
                inserted.append(block.id)
            }
        }
        let removed = (previous?.blocks ?? []).map(\.id).filter { !newIDs.contains($0) }
        let provisional = provisionalTail ? next.blocks.last.map { [$0.id] } ?? [] : []
        return BlockDelta(
            revision: next.revision, inserted: inserted, removed: removed, changed: changed, unchanged: unchanged,
            moved: BlockOrder.moved(from: (previous?.blocks ?? []).map(\.id), to: next.blocks.map(\.id)),
            provisional: provisional, cancelledRequests: cancelled.sorted { $0.request < $1.request }, fullParse: true)
    }
}

extension MarkdownSession {
    /// Index of each block's first occurrence: a snapshot lists occurrences
    /// block by block in block order.
    static func occurrenceStarts(_ blocks: [BlockDescriptor]) -> [Int] {
        var starts: [Int] = []
        starts.reserveCapacity(blocks.count)
        var next = 0
        for block in blocks {
            starts.append(next)
            next += block.occurrenceCount
        }
        return starts
    }
}

extension SourceText {
    /// Bytes the session has already validated as UTF-8.
    init(validated bytes: [UInt8]) {
        try! self.init(bytes: bytes)
    }
}
