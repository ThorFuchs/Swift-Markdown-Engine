# As built: first end-to-end example

Checkpoint for [ADR 0001](Architecture.md), recorded once when both execution paths first ran
[Pilot.md](../Examples/Pilot.md) end to end. Revisit only if a boundary changes.

Measured on Linux x86_64 (Ubuntu 24.04) with Swift 6.4.2 (swift-6.4.2-RELEASE), 2026-12-19.

## Provenance

| Source | Resolved revision | How it entered |
|---|---|---|
| Swift-MD | `60b6ad0504f86d3de5b660238cdaf683f9bf9fa7` (main, ADR baseline) | History merged at the root, so all 8 targets, tests, notices and `git log` stay intact |
| SwiftUI-MD | `709102a298c91113e6686c49b561762ae74e0011` (main, ADR baseline) | Recorded as a merge parent; 8 targets and 3 test targets copied unchanged, decisions in [Docs/SwiftUI-MD](SwiftUI-MD) |
| Swift-GFM | 1.3.0 = `085a6b9b7c8a` (dependency, unchanged) | Remains an independent package; `main` is `7a6daa2` |

Not imported: upstream workflows, SwiftUI-MD `Adapters/`, `Qualification/` donor copies and qualification
scripts (see [NOTICE](../NOTICE)). No source repository, app pin or release was changed. Open PRs at the
time: none in Swift-MD or SwiftUI-MD; two Dependabot workflow bumps in Swift-GFM.

## Target graph

The real graph of [Package.swift](../Package.swift). Solid arrows are target dependencies; dotted arrows
are trait-guarded products. SwiftUI targets exist only when the manifest is evaluated on macOS.

```mermaid
flowchart BT
    GFM["SwiftGFM<br/>(Swift-GFM 1.3.0)"]
    MD["SwiftMD"] --> GFM
    MD --> ZIP["ZIPFormat (Swift-ZIP 0.1)"]
    W["SwiftMDHTML · SwiftMDText · SwiftMDTypst<br/>SwiftMDEPUB · SwiftMDODT · SwiftMDDOCX · SwiftMDExport"] --> MD
    SEM["MarkdownSemantics<br/>snapshot · occurrences · block IDs · plans · provider contracts"] --> MD
    SEM --> GFM
    COMP["MarkdownCompiler<br/>frozen build · writers · atomic publication"] --> SEM
    COMP --> W
    SES["MarkdownSession<br/>stream · edits · lazy block plan · stale rejection"] --> SEM
    MATH["MarkdownEngineMath<br/>SwiftMathML provider"] --> SEM
    MATH -.->|trait Math| SME["SwiftMathML<br/>(Swift-Math-Engine 1.0.1)"]
    CLI["swift-markdown (CLI)"] --> COMP
    CLI --> SES
    CLI --> MATH
    CORE["SwiftUIMDCore"] --> GFM
    HL["SwiftUIMDHighlight"] --> CORE
    HL -.->|trait Highlighting| SH["SwiftHighlight"]
    DS["SwiftUIMDDocumentStyles"] --> CORE
    CORE --> DOC["DocumentStyles (Swift-Styles 0.2)<br/>roles · properties · themes"]
    DS --> DOC
    subgraph macOS["Apple only"]
        UI["SwiftUIMD"] --> CORE
        ED["SwiftUIMDEditor"] --> UI
        UMATH["SwiftUIMDMath"] --> UI
        UMATH -.->|trait Math| SME
        UDIA["SwiftUIMDDiagrams"] --> UI
        UDIA -.->|trait Diagrams| SD["Swift-Diagrams 0.3"]
    end
```

SwiftUI is not in the headless graph: `MarkdownSemantics`, `MarkdownCompiler`, `MarkdownSession` and the
CLI depend on no UI target.

## Interfaces

| Module | Public surface |
|---|---|
| MarkdownSemantics | `SourceText` (original bytes, SHA-256, BOM, line endings, parser text, offset map) · `DocumentSnapshot.read(_:revision:profile:options:previous:counters:)` with `parse`, `semantic`, `blocks: [BlockDescriptor]`, `occurrences: [Occurrence]`, `diagnostics` · `BlockID`, `DocumentRevision`, `OccurrenceID(revision, block, ordinal)` · `SemanticOptions` (one fence classification) · `SemanticTrace.render` · `ArtifactPlan.make`, `RenderKey`, `RenderParameters`, `MathContext` · `ArtifactProvider`, `MathContextProvider`, `ProviderIdentity(isTestDouble:)`, `ArtifactFailure` (representation, fidelity, cancelled, missing capability, budget) · `EngineCounters` |
| MarkdownCompiler | `CompilationRequest` (source, profile, options, parameters, providers, math context, policy, budget, metadata) · `Compiler.build` → `FrozenBuild` (`results`, `blockingProblems`, `write(_ target)`, `artifactStore()`) · `OutputTarget` html, text, trace, manifest · `Publisher.publish` (staging directory, one rename; strict refuses atomically) · `MediaCatalog` |
| MarkdownSession | `actor MarkdownSession`: `open`, `beginStream`/`append`/`finish`, `apply(SourceEdit(base:range:replacement:))`, `activate`, `setParameters`, `blockPlan(visible:prefetch:)` → `LazyBlockPlan`, `requestRender` → `RenderTicket`, `deliver` → `DeliveryOutcome`, `freeze` · `BlockDelta` |
| MarkdownEngineMath | `SwiftMathMLProvider`: a real `ArtifactProvider` and `MathContextProvider` (Presentation MathML; macros from the engine's own `\gdef` semantics) |
| swift-markdown (`mdc`) | `build`, `check`, `trace`, `plan`, `stream`, `capabilities`, `completions`; see `mdc help` and the [README](../README.md) |

## One source-to-output trace

`swift-markdown trace Examples/Pilot.md` (abridged; the full trace is the `trace` output target):

```text
profile swiftgfm-ast1-cmark27d942c8b0a6-x23-o8194-math-cells-recover
source sha256=fa331cbc4d4d2aae14678296bf3e4a4772dd7f1ffb472b5af77f0b82247466fd bytes=341 bom=false endings=lf
block 1 paragraph id=b2 span=15..74 lines=1 digest=5b51aaeb8b235c2b
  occ 1.0 math.inline span=21..26/exact payload="x^2"
  occ 1.1 math.inline span=38..43/exact payload="x^2"
  occ 1.2 link span=49..66/backend payload="https://example.org/light"
  occ 1.3 footnote-ref number=1 span=67..74/backend payload="note"
block 2 math id=b3 span=76..93 lines=3
  occ 2.0 math.display span=76..93/exact payload="\\frac{1}{2}"
block 4 diagram id=b5 span=144..181      occ 4.0 diagram.mermaid
block 5 diagram id=b6 span=183..236      occ 5.0 diagram.plantuml
block 6 code id=b7 span=238..270        occ 6.0 code.text payload="$x^2$ stays literal.\n"
block 8 footnote-definition id=b9 span=315..340
```

The plan binds both `x^2` occurrences to one render key
(`math.inline|5b029881cc5d|ctx:2a7f54dc1f9b|SwiftMathML@1.0.1|application/mathml+xml|`); each keeps its own
ID and span. `swift-markdown build` writes `index.html` with `<msup><mi>x</mi><mn>2</mn></msup>` twice and
`<mfrac>` once, the Mermaid and PlantUML sources as code, `document.txt`, `trace.txt` and
`build-manifest.json`, which records providers, every binding and its status.

## Measured counts

| Path, Pilot.md | parse | projection | render |
|---|---|---|---|
| CLI `build` (real math, no diagram provider) | 1 | 1 | 2 (shared `x^2`, `\frac{1}{2}`); 2 diagrams missing |
| CLI `trace`, CLI `plan` | 1 | 1 | 0 (planning renders nothing) |
| Session `open` + frozen build of its snapshot | 1 | 1 | as above; the build does not parse |
| Session + `x^3` edit | 2 (one per revision) | 2 | jobs only for the changed formula |
| Session width 320 → 640 | 1 (unchanged) | 1 | invalidates the 2 diagram keys only |
| Native preparation from the session snapshot (`MarkdownPreparer.prepare(parsed:)`) | 1 | — | — |

## Providers

| Provider | Version | Kind | Where |
|---|---|---|---|
| SwiftMathML (Swift-Math-Engine) | 1.0.1, `f18178bdf66c` | real; MathML and macro context | `MarkdownEngineMath`, trait `Math` |
| MediaCatalog | content digest | real; host-admitted bytes only, no IO | `MarkdownCompiler` |
| DiagramDouble, MathDouble | 1 | **test doubles**, `isTestDouble: true` in every result and manifest | tests only |
| Swift-Diagrams engines | 0.3 | not linked on Linux (WebKit, Java); `SwiftUIMDDiagrams` on macOS | — |
| Swift-Diagram-Engine runtime (added later) | 0.7.0 (was main `e065483`) | real; `DiagramRuntimeProvider`, backends Apple only | `MarkdownEngineDiagrams`, trait `Diagrams` |

## Test evidence

The 2026-12-20 evidence for input switching, equal-profile parity, N to N+1 under load, chunked input and
consumer graphs is in [EVIDENCE-2026-12-20.md](EVIDENCE-2026-12-20.md).

`Scripts/verify-engine.sh` reproduces everything below. `swift test`: **247 passed, 0 failed, 3 known issues**
= Swift-MD 74 + SwiftUI-MD portable 159 (both equal to their baselines) + engine 14.

| Engine test | Proves |
|---|---|
| `pilotMatchesExpectedDigestRangesAndKinds` | SHA-256, inline and display ranges, `$x^2$` literal in the text fence, reference, footnote, table, Mermaid, PlantUML |
| `headlessBuildAndSessionAgreeOnOneTrace` | identical trace from the compiler and the session; one parse each |
| `streamingAcrossCutsMatchesAFreshParse` ×4 | cuts inside `Ü`, the display delimiter, the opening fence and the footnote; LF, CRLF, BOM, BOM+CRLF; offsets recomputed per variant; equal to a fresh parse and to the LF meaning |
| `streamBuffersAnIncompleteScalar` | incomplete UTF-8 waits for the next chunk |
| `editingTheSecondFormulaRejectsTheLateOldResult` | `x^3` edit: expected result digest, untouched block IDs, one changed block, new key, late old result rejected, frozen revision 1 still `x^2` |
| `editsAgainstAStaleBaseOrSplittingAScalarAreRefused` | base revision and scalar-boundary validation |
| `missingDiagramProviderPreviewKeepsSourceAndStrictPublishesNothing` | preview keeps source and diagnostics at both diagram locations; strict leaves an existing publication and no staging directory; strict succeeds with a labelled double |
| `exhaustedBudgetIsAReportedFailureClass`, `aRepresentationFailureIsNotPassedOffAsArtwork` | separate failure classes at source locations |
| `widthChangeInvalidatesLayoutButNotTheGrammar` | width-only change |
| `lazyPlanRendersVisibleBlocksThenBoundedPrefetch` | visible, prefetch, placeholder, active source block |
| `orderedMacroContextsKeepTheirOwnOccurrence` ×2 | `\v+1` twice around a redefinition, then in a footnote; contexts in source order; edit converges |
| `nativePreparationReusesTheSessionParse` | SwiftUIMDCore prepares from the session's parse |

External clients, built as separate packages:

- `Clients/HeadlessClient`: `traits: []`, imports `SwiftMD`, `SwiftMDTypst`, `MarkdownCompiler`; resolves only
  Swift-GFM, Swift-ZIP, Swift-YAML with its Swift-JSON, Swift-Styles and its Swift-Color, links no math engine, runs the pilot with one parse.
- `Clients/WriterParity`: the old build (Swift-MD by URL at `60b6ad0`) and the candidate (this package by
  path) produce byte-identical HTML, text and Typst for the pilot, in separate builds so no identity is
  duplicated.
- `Clients/AppleClient`: `SwiftUIMD`, `SwiftUIMDEditor` and the session; prepares native blocks from the
  session's parse. Builds only on macOS.

## Not covered here

- macOS, iOS and visionOS: no Apple SDK in this environment. The SwiftUI targets, `Clients/AppleClient`,
  `SwiftUIMDTests` and the NR10.3 minimum-OS matrix have not run against this candidate.
- No real diagram renderer runs on Linux; diagram success paths use a labelled test double.
- The CI workflow of the source repositories was deliberately not copied. The engine's own `.github/workflows/ci.yml` was added later: Linux runs `verify-engine.sh` with pinned Typst and EPUBCheck; macOS runs it with the Apple client, the pilot with real diagram backends, and iOS and visionOS simulator builds.

## Runner selection

Linux verifies the engine and runs the compiler qualification on every CI event.
A Linux job compares the tested tree with the pull request base or previous
push. The first push of a new branch uses the merge base with the default
branch. It skips Apple verification only for documentation and branding changes
listed in the workflow. The executable Markdown inputs under `Examples`, API
baselines, native sources, dependency pins, scripts and CI configuration retain
native verification. Manual runs always exercise both platforms.

Run `sh Scripts/build-docc.sh --portable .build .build/portable-docc` to check
both SwiftMD and SwiftUIMDCore catalogs with warnings as errors on Linux.
The SwiftUIMD catalog depends on the SwiftUI product and stays outside the
portable set. A change to that catalog still schedules Apple checks.

## Boundaries that need a decision

1. **Writer binding by occurrence.** Resolved after the first example, as decided in the Atlas review.
   Swift-MD gained `ArtifactOccurrence` (request, innermost block range, ordinal among equal requests in
   that block) and `ArtifactCursor`; every writer counts uses while it walks and looks the occurrence up
   first. `FrozenBuild.artifactStore()` binds every result to its occurrence and binds a request as a whole
   only when all its uses share one render key. `occurrence-binding-ambiguous` remains only for a use in no
   positioned block. The API change is additive; hosts that bind by request see no difference.
2. **Builtin macro override.** Resolved with Swift-Math-Engine 1.2.1: a macro of the document replaces every
   builtin command, such as the accent `\v`, as in KaTeX.
3. **Diagram fence languages.** The engine classifies `plantuml` and the other Swift-Diagrams fences as
   diagrams. Swift-MD's default options classify only `mermaid`; its old API is unchanged, so old clients
   still see PlantUML as code.
4. **Incremental parsing.** The session parses the whole source on every revision and reuses identities
   and artwork for untouched blocks. Native views no longer parse on their own:
   `MarkdownSession.nativePreparation()` prepares the session snapshot's parse with `MarkdownPreparer`
   and carries over every block whose session identity and `BlockContentKey` are unchanged, together with
   the prepared document of its revision, so `MarkdownView(block:in:)` keeps identity and layout across
   edits. Content keys include resolved references, so a block whose link target changed is prepared anew.
   Still open: a windowed parse (SwiftUIMDCore P1-3) as the session's parse step, once its equivalence
   proof covers the engine snapshot.
   Measured later (`SessionScaleTests`, 2 MB book, 4,650 blocks, release): an edit takes 129 ms, of which the
   SwiftGFM parse is 47 ms; the windowed editor path takes 22 to 36 ms. See
   [BlockEditorSession.md](BlockEditorSession.md), gap 4.
   Session edit work (#11): every revision is still one full SwiftGFM parse (`BlockDelta.fullParse` stays
   true). The reader takes a block digest from the previous snapshot when the block lies wholly in the
   common prefix or suffix of the two parser texts (same kind, same or shifted range, so the same bytes),
   counted as `blockDigestReused`; `SourceText.sha256` is computed on first use, so an edit no longer hashes
   the whole document. `BlockDelta.changed` also lists a byte-equal block whose occurrences resolve
   differently (a link reference, footnote number, heading anchor or math macro defined elsewhere).
   `IncrementalParityTests` compares the session with a clean reading after every change: 60 seeded random
   edits for LF, CRLF, BOM+LF and BOM+CRLF with `.standard` and `.publication` (front matter), structural
   moves, duplicates and undo with identities, a distant reference and macro change, width-only changes,
   cancelled and carried render tickets, stale delivery and a frozen revision. Release benchmark
   (`ENGINE_BENCHMARK=1 swift test -c release --filter SessionBenchmarkTests`, Linux x86_64, 4 vCPU Xeon
   2.1 GHz, Swift 6.4.2, 30 edits, two paired runs): a text edit in the 2 MB book went from 88 and 85 ms to
   64 and 67 ms median (parse 35 ms, projection 4 ms, reader 22 to 10 ms, source 15 to 5.5 ms); 20 KB
   control 1.0 to 0.5 ms; peak RSS unchanged at about 100 MB. One digest per edit is hashed again.
   A windowed parse was not adopted: the snapshot hands the whole SwiftGFM tree and semantic model to native
   preparation and the compiler, and splicing trees would move grammar decisions out of Swift-GFM.
5. **Dependency resolution.** The merged package resolves Swift-Highlight 1.12.0 within SwiftUI-MD's
   `from: "1.1.0"` range, where SwiftUI-MD's lock held 1.1.0. All 159 SwiftUI-MD tests pass with it.
6. **Package identity.** Consumers that switch from the Swift-MD or SwiftUI-MD URLs to this repository get a
   new package identity; product and module names are unchanged. No consumer has switched.

## Compiler targets after the first example

The sections above describe the first example at `aa0724a`. The targets were added afterwards in ADR order;
each writes from the same frozen snapshot and artifact store.

| Target | Math | Diagrams | Independent check |
|---|---|---|---|
| EPUB (`--target epub`) | SwiftMathML MathML | SVG from the provider | EPUBCheck 5.2.1: 0 errors, 0 warnings |
| Typst (`--target typst`) | SwiftMathTypst native Typst math | named assets in the project | Typst 0.15.1 compiles without warnings |
| DOCX (`--target docx`) | Office Math from the TeX (`SwiftMathOMMLConverter`; `MathMLToOMML` for formulas that exist only as MathML) | PNG or JPEG, SVG with a raster fallback | pandoc 3.1.3 reads the equations back as TeX; LibreOffice 24.2 imports them as formula objects |
| PDF (`--target pdf`) | the Typst project's native math | the Typst project's assets | typeset in process by Swift-Typst 1.7.0 (Typst 0.15.1, trait `PDF`); poppler reads title and text |
| ODT (`--target odt`) | MathML as embedded ODF formula objects (`Object<n>/content.xml`, editable in LibreOffice Math); pictures when only a picture was supplied | PNG or JPEG, SVG | LibreOffice 24.2 opens it and lays every formula out (PDF export read back with poppler). `OfficeMathML` completes the MathML for it: operands, bracket pairs, accents as plain signs |
| LaTeX (`--target latex`) | TeX where every command is standard LaTeX or amsmath, otherwise TeX as code (`math-as-source`) | source as code (`diagram-as-source`) | no TeX engine in CI; the article structure, title and formulas are checked as text |

ODT and LaTeX (2026-12-20) moved from the host's own writer calls into the compiler. Both read the frozen build
like every other target; `Compiler.buildTargets` puts ODT in the office family with DOCX (PDF diagrams plus raster
conversion) and LaTeX with the pages. `CompilationRequest.pageSetup` (`PageSetup`: paper A4 or Letter, body size,
heading page breaks) is the host's page configuration for DOCX, ODT and LaTeX; the CLI takes `--paper`. Strict
publication refuses a LaTeX formula or diagram written as source, as for every other writer.

### Document compiler qualification (2026-12-20)

`Scripts/qualify-compiler.sh` builds `Examples/Qualification.md` (YAML front matter, 14 formulas including
`aligned`, `pmatrix`, `cases` and an array with a column rule, five diagram languages, a local image, an aligned
table, task and nested lists, an alert, a footnote) into every target and checks each output with an independent
reader. Linux CI runs it as a preview (no diagram backend is linked, so exactly the five diagrams fall back to
source); macOS CI runs it strict, so every diagram must render in every target.

- Front matter: `SemanticOptions.publication` (the CLI's setting) reads a leading YAML block as
  `DocumentSnapshot.frontMatter`; its bytes are blanked for the parser, so every later offset is unchanged.
  Swift-YAML reads the values; an entry that is not valid YAML is left out with a warning.
  `title`, `author` and `lang` reach the HTML title and language, EPUB metadata, the Typst `document` and `text`
  set rules, and the PDF info dictionary; `CompilationRequest.metadata` overrides them. `.standard`, the
  default of `CompilationRequest` and `MarkdownSession`, keeps the block as Markdown, so a session snapshot and a
  build still agree; a host that wants metadata in both opts in for both.
- PDF: `OutputTarget.pdf` hands the Typst project to an injected `PDFRenderer`; `MarkdownEnginePDF` supplies
  Swift-Typst's embedded compiler (no subprocess, reproducible bytes). A `traits: []` client still resolves only
  Swift-GFM, Swift-ZIP, Swift-YAML with its Swift-JSON, Swift-Styles and its Swift-Color.
- Pages: `CompilationRequest.stylesheets` adds trusted CSS to HTML and EPUB; the CLI adds
  `SwiftMathMLProvider.pageStylesheet`, without which array rules and row gaps of Swift Math's MathML are not
  drawn. `CompilationRequest.theme` styles both from a DocumentStyles `ResolvedTheme`: its rules follow the
  writer's default CSS, and `stylesheets` follow the theme. An HTML page has the colors of the request's
  appearance; a book has light and dark, and the reading system picks. Fonts are named, not embedded. LaTeX gets
  the theme as `theme.sty` and then needs LuaLaTeX. DOCX and ODT get the theme as
  their named styles: `DOCXOptions.theme` and `ODTOptions.theme` take the parts that Swift-Styles projects, and
  the writers add what depends on the neighbors of a paragraph (`WordProcessorLayout`). A quote or an alert is a
  row of paragraphs with the same box, so code or a list two levels deep inside it moves the box to the right.
  Typst gets the theme as the module `theme.typ`, which `main.typ` applies, and the PDF is typeset from both.
  `SwiftTypstPDFRenderer.renderer(fonts:)` takes the font files of the theme; without them Typst replaces a
  family and the build reports a `pdf-warning`. The CLI has no option for a theme.
- Before the text: `CompilationRequest.titleBlock` and `contents` become a `DocumentOpening` that every writer takes.
  Typst and LaTeX build the contents themselves, ODT refers to the pages of bookmarks, and DOCX has a field that
  only Word fills with page numbers. LaTeX shows at most five levels. EPUB keeps its navigation document instead.
- Parts with pages of their own: the projection keeps the comments `<!-- page: landscape -->`, `<!-- page: index -->`
  and `<!-- page: end -->` as HTML blocks, so block positions and identities don't change, and reports marks that
  don't work. Every writer skips them and asks `SemanticDocument` for the runs between them. The compiler has no
  page style, so it uses turned paper and two columns. The native views of a whole document leave the comments out;
  a view of one block, as in the editor, and a misspelled comment show them. In LaTeX a table in an index can't
  break across pages.
- Images: `LocalMedia.catalog(for:in:)` admits relative images inside the document's directory for hosts that
  publish a file; nothing is fetched and paths that leave the directory are skipped.
- Print: the CLI resolves Typst and PDF with PDF diagram artwork, because Typst cannot draw SVG labels written
  as `foreignObject` (Mermaid); the qualification fails on any Typst warning. The `PDF` trait links Swift-Typst on
  macOS and Linux only: its prebuilt bridge does not resolve for the iOS and visionOS simulator builds.
- DOCX: `MathMLToOMML` writes stretchy fence pairs as `m:d` delimiters (matrices, `cases`, `\left…\right` grow
  with their content in Word) and matrix column alignment as `m:mcJc`. The CLI resolves DOCX separately with PDF
  diagram artwork rasterized by `PDFRasterConverter.pdfToPNG` (Apple platforms) from the same snapshot, and
  `Publisher.publish(_:to:)` writes both builds as one atomic publication.
- Frozen revisions (#10): `Compiler.build(snapshot, request:)` treats the snapshot as authoritative and reports
  a different source digest, parse profile or semantic options (`.standard` vs `.publication`, diagram languages)
  as `FrozenBuild.inputProblems` (`snapshot-mismatch`): an error under strict publication, a warning in a
  preview. A snapshot from an unfinished stream is `isProvisional` (`provisional-source`), so a provisional tail
  never becomes a final publication. Building a frozen session revision adds no parse.
- Switching input (`StreamTransitionTests`): a stream is a transaction. `beginStream()` returns the cancelled
  render requests of the confirmed revision N, which stays in `MarkdownSession.confirmed`; `snapshot`, `freeze()`
  and `blockPlan` are nil until the first complete scalar, then a provisional preview at a new revision. Only a
  successful `finish()` confirms. A malformed byte, an incomplete scalar at `finish()`, a failed read,
  `cancelStream()` or a cancelled calling task (`SessionError.cancelled`, checked before and after the read, no
  parse when cancelled before) closes the stream and restores N under N's revision. `beginStream()` during a
  stream restarts it. A build of N frozen before the switch stays N. On `d9b4c6b` `freeze()` returned N
  (`isProvisional == false`) after `beginStream()` and an old ticket was still issued.
- One render per key and publication: `Compiler.buildTargets(_:request:targets:rasterConverters:)` builds pages
  (SVG), print (Typst and PDF with PDF diagrams) and Word (PDF rasterized) from one snapshot, and each later build
  reuses the successful results of earlier ones by render key (`ArtifactResolver.resolve(reusing:)`, counted as
  `renderCacheHit`; bytes still count against the budget). Nothing outlives the call. The CLI uses it.
- Known limits: strict refuses a formula Typst can only approximate (an array `\hline` reports
  "Horizontal rules end at the array's cells"); alert titles are English in every language; LibreOffice shows
  an operator that opens an `aligned` cell as a placeholder, which pandoc and Word read correctly.

`swift test` with `TYPST_BIN` set: Swift-MD 75 + SwiftUI-MD portable 159 + engine 24 passed, 3 known issues.

### Diagrams through Swift-Diagram-Engine

Swift-Diagrams 0.3 is replaced by the Swift-Diagram-Engine candidate, pinned to a reviewed main revision
until it is released: first `17cb819` (its PR 1), since 2026-12-20 `e065483`, which converts diagram font sizes
between CSS pixels and typographic points (Diagram Engine PR 7) and requires Mermaid 0.4.2, ECharts 0.3.0,
Vega-Lite 0.2.0, AntV 0.2.0, PlantUML 0.2.0 and DiagramKit 0.3.1. Since 2026-12-23 the package follows the released
0.7 line, which uses Swift-Styles instead of Swift-DesignTokens and
needs `pkg-config`, `libharfbuzz-dev` and `libfreetype-dev` on Linux. Its new temporal, colour and map engines are
linked on macOS and iOS only. Its `Diagrams` and `DiagramEngines` products keep their names, so
the package graph has one `Diagrams` module. `MarkdownEngineDiagrams` adds `DiagramRuntimeProvider`, a real
`ArtifactProvider` over an injected `DiagramRuntime`. The CLI injects `DiagramRuntime.standard()`.

- Document style (SwiftUI-MD PR 61, imported 2026-12-20): `DiagramDocumentStyle` builds light and dark
  `DiagramStyle` values from the DocumentStyles theme (font, size in points, ink, background, rule, accent,
  palette). `DiagramArtworkProvider(documentStyle:)` passes them as `DiagramRequest.style`, and the style is
  part of the artwork identity. SwiftUI-MD built this on Swift-Diagrams 0.4; here it runs on Swift-Diagram-Engine,
  whose DiagramKit 0.3.1 has the same `DiagramStyle`. Its two tests run on macOS (`SwiftUIMDDiagramsTests`).
- Parts of a diagram: the theme's roles `diagram.node` to `diagram.legend` become `DiagramStyle.parts`. A gradient
  gives its first color and a dashed line is drawn solid. What each language shows is in the Diagram Engine's
  `Docs/DiagramParts.md`. The mapping is in the portable target `MarkdownDiagramStyle`, which the native views and
  `DiagramRuntimeProvider(runtime:documentStyle:)` share, so exported documents can draw in the same style. The
  host passes `DiagramDocumentStyle(theme)`; `CompilationRequest.theme` alone doesn't reach a provider.
- On Linux no backend is linked. Both pilot diagrams are reported as missing capabilities with the runtime's
  reason ("not available on linux; it is linked on macOS, iOS, visionOS"). The source stays, and strict refuses.
- `DiagramProviderTests` drive the real runtime with a labelled Mermaid test backend: SVG artwork, dark
  appearance from `RenderParameters.appearance`, and PlantUML missing with its reason.
- Appearance is its own layout dependency. `CompilationRequest.alternateAppearances: [.dark]` (CLI
  `--dark-variants`) plans a second key set; only providers that list `.appearance` render again, and their
  results reach writers as `Artifact.appearance == .dark` variants. HTML writes both with the page's
  `prefers-color-scheme` switch. A failed dark variant blocks strict publication.
- `ResourceBudget.maximumBytesPerArtifact` fails one oversized artifact as `budget-exhausted` without
  touching the others.
- The provider identity lists every registered backend with its engine version, so engine releases change keys.
- Not yet run: `SwiftUIMDDiagrams` against the candidate and real Mermaid or PlantUML artwork, both macOS only.
  DOCX takes diagrams only as PNG or JPEG (SVG with a raster fallback); the runtime gives SVG or PDF.
- With the `Diagrams` trait on, SwiftPM resolves the Diagram Engine's whole graph, including its binary
  bridges, also on Linux. `Clients/HeadlessClient` (`traits: []`) still resolves only Swift-GFM,
  Swift-ZIP, Swift-YAML, Swift-JSON, Swift-Styles and Swift-Color.
`MathMLToOMML` refuses MathML elements it does not map (`unsupported`); the DOCX writer then falls back
to the next representation and strict publication refuses that fallback.

### Artifact resolution without the compiler

`MarkdownArtifacts` holds `ArtifactResolver.resolve(_:providers:…)`, `ArtifactResolution` (plan, appearance
variants, results, `blockingProblems`, `artifactStore()`), `ResourceBudget`, `PublicationPolicy` and
`MediaCatalog`. It depends only on `MarkdownSemantics` and `SwiftMD`, so a host with its own writer, such as a
Quick Look extension, resolves and binds artwork without linking writers or the publisher. `MarkdownCompiler`
re-exports it; `FrozenBuild` wraps one resolution and keeps its API. `DiagramRuntimeProvider` returns the planned
format: PDF when PDF is preferred (Typst, print), SVG otherwise.
