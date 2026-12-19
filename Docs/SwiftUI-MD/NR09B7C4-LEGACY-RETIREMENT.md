# NR09B.7c.4: retire the legacy native renderer

Owner decision (NR10, 2026-12-09): retire and remove the legacy
`NativeMarkdownStyle`/`NativeMarkdownRenderer` path. Semantic style is the
only native style.

## 7c.4a: qualification consumers use the production semantic session

The adapter and NR08D qualification tests no longer drive
`MarkdownView(document:)`, `NativeRichDocumentSession`,
`NativeCodeHighlightSession` or `NativeImagePresentationSession`. They drive
the production `NativeSemanticDocumentSession` with the canonical default
style and render the exact `NativeSemanticPresentationView` that the public
source views show. Test function names, fixtures, providers, evidence file
names and pins are unchanged. No production code changes in this step.

Ported:

- `SwiftUIMDRich`: `actualKaTeXArtworkDrawsThroughNativeBlockAndNR06Attachment`,
  `actualSourceDrivenMathAndMermaidUseTypedOccurrences`,
  `actualLegacyProviderRunsProductionSessionAcrossAppearanceAndRefusal`,
  `realMathAndMermaidComposeWithHostImagesAndDiagramLayout`. A shared
  `SemanticFixtureSupport.swift` was added; it contains no tests.
- `SwiftUIMDHighlight`: `actualSwiftHighlightTokensDrawInNativeCodeBlocksAcrossThemesAndWidths`.
- `NR08D`: both integrated tests. The harness is now one semantic session.

Semantic differences, stated rather than hidden:

- Each width is a separate width-specific native preparation. Snapshots
  render the preparation at its prepared width.
- Inline formulas are measured attachments. A refused inline formula stays
  delimited source text and is not a binding entry. Counts are expressed as
  attachments plus block artwork: 6 ready = 4 inline + 2 blocks.
- Statistics: `nativeBuilds` becomes `planBuilds`, `projectionBuilds`
  becomes `nativePreparations`, and analysis attempts are per session. The
  receipt keys are renamed accordingly.
- NR08D "style change" is now a host reading adjustment (`textPercent 110`)
  on the same revision, because `.system`/`.editorial` no longer exist. The
  rich key is unchanged, so the producer is not called again: 12 calls,
  where the legacy session's full reset made 13.
- The diagram block witness adds the semantic code block's admitted local
  spacing to the expected heights.
- The partial "image-only" publication is witnessed by a presentation of
  the same source without a rich provider.

The native result is confirmed only by macOS CI.

### 7c.4a CI correction

The first macOS run of `7616fc0` failed to compile the rich adapter tests:
`main actor-isolated property 'preparation' can not be referenced from a
nonisolated context` (`SemanticFixtureSupport.swift:35`, `:42`). The
presentation value is `@MainActor`; the helpers `semanticRoot`,
`semanticQuoteChildren` and the NR08D `FixtureBlocks.init` are now
`@MainActor`. Test-only change, no assertion changed.

## 7c.4b — legacy deletion

Every consumer is already on the semantic session (7c.3, 7c.4a), so this
step only deletes code and migrates the remaining shared types.

**Sources deleted.**
- `MarkdownPresentationSession`, `NativeMarkdownRenderer` and `NativeMarkdownStyle`.
- `NativeCompoundBlocks` and `NativeCodeHighlightSession`.
- `NativeInlineMathPresentation`, `NativeRichBlockBindings` and `NativeDocumentImages`.
- `Blocks/{CodeBlockView, DeferredBlockView, NativeListView, NativeQuoteView, NativeTableView, ParagraphView, ThematicBreakView}`.
- `NativeRichDocumentSession` and `RichDocumentIdentity` (from `NativeRichMarkdownView.swift`).
- The `MarkdownView(document:)` initializer.

**Moved, not changed.**
- `NativeRichResolution` now lives in `NativeSemanticRichArtwork.swift`.
- `NativeStandaloneImage`, the image-resources environment key and `nativeImageResources(_:)` now live in `NativeSemanticImages.swift`.
- `NativeCodeHighlighting.swift` keeps only `NativeCodeScopeStyle`, `NativeCodeTheme` and `NativeCodeHighlightOptions`.

**Narrowed.**
- `NativeRasterImage.matches(_ document:)` is removed.
- `NativeInlineText` no longer carries a legacy math plan, and `MarkdownInlineView` reads no legacy environment values.
- `NativeSemanticTable` drops the unused `inlineMath:` parameter.
- The sequence presentation now resets only `nativeImageResources`.

**Tests deleted with the code they exercised.**
- Whole files: `MarkdownPresentationSessionTests`, `NativeBlockRenderingTests`, `NativeCodeHighlightTests`, `NativeCompoundRenderingTests`, `NativeMathIntegrationTests` and `NativeRichLifecycleTests`.
- `NativeImagePresentationTests` keeps only its raster-admission bound test.
- `NativeRichArtifactTests` keeps its first two (provider-neutral) tests.
- The math case of `NativeSemanticTableCompositionTests` now binds through `attachments:`. A foreign-revision binding is rejected with `unknownOccurrence`.

The semantic equivalents of the deleted tests are in the NR09B.7a–7c slices and in the 7c.4a ports. The native root inventory in `Scripts/verify-nr09b-context.py` drops from 109 to 74; portable Core stays at 112. The README documents only the semantic API.

**Limitations.**
- The deletion is checked on Linux with the portable build, a syntax parse of every native file and a symbol scan.
- SwiftUI compilation and native tests are confirmed only by the macOS CI of this commit.
- Historical NR0x documents still name the removed types; they remain evidence, not API documentation.

### 7c.4b CI correction

The first macOS run of `5572cdc` did not compile `NativeSemanticPublicViewTests`.
The 7c.3 witness still read the removed `MarkdownView.document` property and
treated `semanticRequest` as optional. The witness now reads the
non-optional `Result` directly and drops the `document == nil` assertion,
because the property no longer exists. The assertions on the request, style
and source are unchanged.

### 7c.4b evidence gate

After the compile fix, the macOS tests pass. The required-evidence step then
failed because `nr09b-table-catalog-{fallback,combined,revoked}.png` were
missing. Those images came from the deleted legacy
`tableCatalogBindsInlineImagesAndConservesCurrentMath` witness.

The gate stays unchanged. A semantic successor in `NativeSemanticImageTests`
now produces the same three images:
`nr09b7SemanticTableCatalogBindsCellImagesAndConservesMath`.

- **Inputs:** the same table source with `.enabledIncludingTableCells`. Table-cell images bind only through the exact-source catalog.
- **Fallback:** no catalog. No red pixels.
- **Combined:** both admitted badges are painted. The unadmitted key keeps its literal label.
- **Revoked:** empty catalog. No red pixels.
- **Math:** the table-cell math attachment is painted in all three states.

The native root inventory is now 75.

### 7c.4a NR08D receipt verifier

With the isolation fix (`99bd8ee`), both NR08D tests pass on macOS. Then
`Scripts/verify-nr08d-evidence.py` failed with
`Incorrect integrated receipt nativeBuilds`. The 7c.4a port moved the receipt
to the single semantic session, but the verifier still expected the legacy keys.

The verifier now expects the semantic keys, still with exact values:

| Legacy key | Semantic key | Expected | Basis |
|---|---|---|---|
| `nativeBuilds=2` | `planBuilds` | 3 | Asserted by the test: light, dark, adjusted |
| `analysisAttempts=1` | `analysisAttempts` | 1 | Asserted |
| `producerCalls=13` | `producerCalls` | 12 | Asserted: one rich key per appearance, 6 requests each; no separate legacy math session |
| `cacheHits=8` | `cacheHits` | 2 | Asserted after the dark pass; the session's rich cache serves the adjusted and revoked passes without consulting the provider |
| `projectionBuilds=3` | `nativePreparations` | 13 | Derived, see below |

- **Derivation of 13:**
  - Light pass: 1 initial preparation plus 4 ready inline formulas.
  - Narrow width: 1.
  - Dark pass: 1 plus 4.
  - Adjusted plan: 1.
  - Revoked catalog: 1.
- **Pinning:** the verifier now prints the actual value on a mismatch. The value is pinned by the next macOS run.
- **Retired metric:** the legacy `projectionBuilds` count (legacy highlight projection) has no semantic counterpart. Code highlight correctness stays asserted by the test.

## Observed CI evidence (7c.4)

`b86cee4` is green on macOS (`core (xcode-27)`) and Linux (`core (ubuntu-24.04)`):

| Suite | Tests | Result |
|---|---|---|
| Native root | 75 | Exact methods passed |
| Portable Core | 112 | Exact methods passed |
| Highlight | 6 portable + 1 native | Passed |
| NR09A witness | 17 | Passed |
| Rich adapter | 7 | Passed |
| NR08D | 2 | Passed |

- All required PNG evidence gates pass, including the semantic `nr09b-table-catalog-*` images.
- The exact NR08D receipt check passes, which confirms the derived `nativePreparations=13`.
- Earlier commits of this slice failed as recorded above: `7616fc0`, `99bd8ee`, `5572cdc`, `462445d` and `a8c0fa4`.
