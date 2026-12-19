# NR10.5 R4 — engine conformances

Status: slice R4 of
[NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md)
(§3.2; gate of the former "R3 engines" row in §4). It builds on the engine
host of [NR10-5-R3-ENGINE-HOST.md](NR10-5-R3-ENGINE-HOST.md). R5 adds the
trait packaging that wires these registrations into a plain `MarkdownView`.

## 1. Change

### Annotation engines (public API)

```swift
// SwiftUIMDCore (portable)
MarkdownAnnotationEngineRegistration(identity: String,
    make: @escaping @Sendable () throws -> any CodeHighlightProvider)  // init?
// SwiftUIMD
MarkdownEngineCatalog.adding(_: MarkdownAnnotationEngineRegistration) throws(MarkdownEngineCatalogError)
MarkdownEngineCatalogError.annotationClaimedTwice
```

- An annotation engine analyses a document's typed code fences and raw
  HTML into scoped runs (highlighting). The registration holds a factory,
  never an instance, and is refused (nil) for an identity outside 1 to 256
  UTF-8 bytes.
- The registration lives in Core so that the portable highlight adapter can
  provide one without a SwiftUI dependency.
- A catalog holds at most one annotation engine. A second one is refused
  (`annotationClaimedTwice`); an identity shared with an artwork engine is
  refused (`duplicateIdentity`). Catalogs also compare by the annotation
  engine's identity.
- `Docs/API/SwiftUIMDCore.api.txt`, `Docs/API/SwiftUIMD.api.txt` and the
  Core DocC topic "Provider inputs" change in the same commit.

### Engine host (package)

- The host creates an annotation engine only when the first document with
  analysable code (`CodeHighlightInput.collect` non-empty) asks for it.
- One analysis per engine identity and content revision is shared by
  every view of a document. Concurrent requests share one run. Up to 16
  analyses are kept; the least recently used leaves first.
- Annotation engines take part in the same lease and release as artwork
  engines.

### Session

- An explicit `NativeCodeHighlightOptions` provider still wins. Without
  one, the catalog's annotation engine is used, with the default light and
  dark code themes. The analysis key holds the engine identity instead of
  the provider instance.
- A document without code never starts the annotation engine.

### Adapter registrations

| Adapter | Registration | Identity | Kinds | Limit |
|---|---|---|---|---|
| `SwiftUIMDMath` | `MarkdownArtworkEngineRegistration.swiftMathEngine` | `SwiftMathEngineProvider.revision` | `mathInline`, `mathDisplay` | 2 |
| `SwiftUIMDRich` | `MarkdownArtworkEngineRegistration.mermaidDiagrams` | `LegacyRichProvider.revision` | `mermaid` | 1 (one offscreen web view) |
| `SwiftUIMDHighlight` | `MarkdownAnnotationEngineRegistration.swiftHighlight` | `CodeHighlightPreparation.revision` (`swift-highlight-1/scopes-1`) | annotation | — |

- Formulas belong to Swift Math Engine; the rich adapter's registration
  claims only Mermaid, so KaTeX is not reachable through a catalog. The
  explicit `LegacyRichProvider` path is unchanged until R6.
- No producer, pin or manifest changes.

## 2. Tests

| Gate | Test | Where |
|---|---|---|
| Registration identity bounds | `nr105AnnotationRegistrationBoundsItsIdentity` | Core (portable), 130 → 131 |
| One annotation engine per catalog | `nr105CatalogHoldsOneAnnotationEngine` | native |
| Annotation engine only for code | `nr105AnnotationEngineStartsOnlyForCode`: plain text creates nothing; a code document creates one engine and one analysis; release after use | native |
| One analysis for every view | `nr105OneAnalysisServesEveryView`: two sessions of the same document share one analysis (one cache hit) | native, 110 → 113 |
| Swift-Highlight conformance | `nr105SwiftHighlightRegistrationCreatesTheAnalyserLazily`: the registration's engine analyses a real fence | highlight adapter, 6 → 7 |
| Swift Math Engine conformance | `nr105SwiftMathEngineRegistrationRendersThroughTheEngineHost`: inline and display formula through the real engine and the host | math adapter, 5 → 6 |
| Mermaid conformance | `nr105MermaidRegistrationRendersOnlyDiagramsThroughTheEngineHost`: the diagram renders; a formula stays source | rich adapter, 7 → 8 |

The inventory checks (`verify-nr09b-context.py`, `verify-nr07c-math.py`,
`verify-nr08d-evidence.py`) expect the new counts.

## 3. Verification

- Linux (Swift 6.4.3): Core builds; the Core public API check passes (594
  symbols); the Core tests and the portable highlight adapter tests pass.
- The native and math/rich adapter tests, the SwiftUIMD public API check
  and DocC run in CI on macOS (xcode-27, macOS 15 runtime) and the iOS 18
  simulator runtime.

## 4. Limitations

- **Wiring:** a host still builds the catalog itself. R5 makes it
  automatic through package traits.
- **Annotation themes:** the catalog path uses the default light and dark
  code themes. A custom theme still needs the explicit options.
- **One annotation engine:** a catalog cannot combine highlighters per
  language.
- The R3 limitations (consumed environment, memory pressure, per-view
  stores) still apply.
