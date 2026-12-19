# NR10.5 R3 — engine catalog and lazy engine host

Status: slice R3 of
[NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md)
(§3.2–3.3; gate of the former "R2 engine host" row in §4). R4 adds the
engine conformances (Swift Math Engine, Mermaid, Swift-Highlight), R5 the
trait packaging that makes the catalog automatic.

## 1. Change

### Public API

```swift
MarkdownArtworkEngineRegistration(identity: String, kinds: Set<SpecialContentKind>,
                                  concurrencyLimit: Int = 1,
                                  make: @escaping @MainActor @Sendable () throws -> any NativeRichArtifactProvider)
MarkdownEngineCatalog.none.adding(_:) throws(MarkdownEngineCatalogError)
View.markdownEngineCatalog(_:)
```

- **Registration:** a stable engine identity, the kinds the engine
  renders, its concurrency limit (1–8) and a **factory**. A registration
  never holds an engine instance. Invalid values (empty or over-long
  identity, no kinds, limit outside 1–8) are refused with nil.
- **Catalog:** immutable, built with `adding(_:)`. It refuses a duplicate
  identity and a kind that another engine already renders
  (`MarkdownEngineCatalogError`). Catalogs compare by identity, kinds and
  limit.
- **Environment:** `markdownEngineCatalog(_:)` sets the catalog for the
  Markdown views below. The default is `.none`. An explicit
  `NativeRichMarkdownView` provider takes precedence over the catalog
  until R5 retires that path.
- `Docs/API/SwiftUIMD.api.txt` and the DocC catalog (topic "Special content
  engines", article "Rendering documents") change in the same commit.

### Engine host (package)

`MarkdownEngineHost`, process-wide (`MarkdownEngineHost.shared` for views):

- **Lazy instances:** it calls an engine's factory only when the first
  request for one of its kinds arrives. It keeps one instance per engine
  identity.
- **Concurrency limit:** each engine runs at most its own number of requests
  at once. A finished request hands its slot to the next waiting one.
- **Shared results:**
  - results are cached by engine identity and exact request (kind, source,
    appearance, point size), across documents and views;
  - the cache is bounded to 512 artworks and 64 MiB, and the least
    recently used result leaves first;
  - concurrent identical requests share one render.
- **Leases and release:** a session holds a lease for each engine its
  document needs; taking a lease creates nothing. When no lease is left and
  no request runs, the instance is released, so WebKit and font resources
  can go away. Views give up their leases when they disappear. Artwork
  already shown stays shown.

### Session

- With a catalog and no explicit provider, the session groups the
  document's (or block's) admitted occurrences by engine. Engines run
  concurrently, one main-actor task per engine that is cancelled with the
  load; within one engine, document order and the
  engine's limit apply. Each result publishes incrementally, as before.
- Kinds without an engine keep their readable source; no engine is created
  for them.
- **Point size:** with no explicit host size (`MarkdownView` passes none),
  it derives from the occurrence's resolved text size (style and reader
  adjustments), never from a per-view value. The rich cache key includes
  the plan key, so a style change re-renders.
- The explicit-provider path (`NativeRichMarkdownView`) is unchanged.

## 2. Tests

Six native tests (macOS), inventory 104 → 110, in
`Tests/SwiftUIMDTests/MarkdownEngineHostTests.swift`:

| Gate (§4) | Test |
|---|---|
| Ambiguous catalogs are refused | `nr105EngineCatalogRefusesAmbiguousRegistrations` |
| An engine is never created without its kind | `nr105EngineIsNeverCreatedWithoutItsKind`: plain text creates none; a math-only document creates only the math engine |
| One instance shared by two documents | `nr105OneEngineInstanceServesTwoDocuments`: one factory call; a formula in both documents renders once (one cache hit); sizes come from the style |
| Math not blocked by a slow diagram | `nr105MathIsNotBlockedBySlowDiagram`: a gated diagram engine holds its render; the formula after it is published meanwhile; opening the gate completes the diagram |
| Release after use | `nr105EnginesAreReleasedAfterUse`: an engine stays while any document leases it and goes when the last releases; cached results need no new instance; a new request creates a fresh one |
| Fallback unchanged | `nr105KindsWithoutEngineKeepTheirSource`: a kind without an engine renders nothing and creates nothing; without a catalog nothing rich is bound, as before |

## 3. Verification

- Linux (Swift 6.4.3): Core is unchanged by this slice. The SwiftUI target
  does not build on Linux.
- The native tests, the SwiftUIMD public API check and DocC run in CI on
  macOS (xcode-27, macOS 15 runtime) and the iOS 18 simulator runtime.

## 4. Limitations

- **Annotation engines:** added in R4, see
  [NR10-5-R4-ENGINE-CONFORMANCES.md](NR10-5-R4-ENGINE-CONFORMANCES.md).
- **Consumed environment:** engines do not yet declare which environment
  inputs they consume. The cache key always contains the appearance and
  point size, so an engine that ignores the appearance renders once per
  appearance.
- **Memory pressure:** engines are released on lease release only; there
  is no memory-pressure release yet.
- **Shared stores:** image catalog, link admission and endnote navigation
  are still prepared per view (see R2c).
