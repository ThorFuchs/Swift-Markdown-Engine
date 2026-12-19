# NR10 intake — native reader coverage and editor entry gate

Audit date: 2026-11-30. This is a source inventory and release-gap
assessment, not a release acceptance, GFM-spec conformance report,
or proof of new native execution. Owner goal: finish the first
read-only native document/block renderer before editor interactions.

## Exact source authorities

| Source | Reviewed identity |
| --- | --- |
| [SwiftUI-MD](https://github.com/ThorFuchs/SwiftUI-MD/tree/efedb142f58e77909e1c64053ecaaab6db05a89e) | efedb142f58e77909e1c64053ecaaab6db05a89e / tree 4f9f179a65d941bc2e4cef13e2ade2584930c98c |
| [Swift-GFM pinned consumer revision](https://github.com/ThorFuchs/Swift-GFM/tree/a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b) | a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b / tree c8480999303e5a18cda6e9c605a94eb05bfa21f8 |
| [Swift-MD 1.3.0](https://github.com/ThorFuchs/Swift-MD/tree/f0c14f24583d0af26921d6e058482c032719e89f) | f0c14f24583d0af26921d6e058482c032719e89f |
| [Swift-MD-Adapters 1.4.0](https://github.com/ThorFuchs/Swift-MD-Adapters/tree/0aa292d8bd7209a31ae162866f714c55a7019d1a) | 0aa292d8bd7209a31ae162866f714c55a7019d1a |

Reviewed producer MarkdownAST.swift, SwiftGFM.swift, MarkdownMath.swift,
Documentation/MATHEMATICS.md; Swift-MD README, Package.swift,
Sources/SwiftMD/MarkdownCompiler.swift, Documentation/INTEGRATED_RENDERING.md,
Documentation/STATUS.md and adapter README; consumer MarkdownPreparer,
PreparedMarkdown, BlockDisplayProjection, InlineTextProjection,
CompoundBlockProjection, NativeMarkdownRenderer, MarkdownView,
NativeRichMarkdownView, NativeRichBlockBindings, NativeInlineText,
NativeInlineMathPresentation, NativeDocumentImages, MarkdownPresentationSession,
native block views, semantic projections and current manifests.
Swift-MD 1.3.0 pins Swift-GFM 1.1.0; this consumer pins a later exact
typed-math producer revision. Do not equate release tag and revision or
repin during this audit.

Exact PR #16 candidate Linux job
[141741823521](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46387622410/job/141741823521):
Swift 6.4.3, 90 exact root + 4 highlight + 17 exact donor = 111 PASS.
Hosted Apple preflight HOLD; native B.6b RED and GREEN execution not yet
independently observed. Earlier NR08D integrated reader was qualified
at ae307893ae9fdb150bb7ced57041277480f27116 (historical 110 macOS,
55 Linux, four iOS SDK builds). Do not combine historical receipts
with current exact-source integrated acceptance.

## 1. All 27 MarkdownNodeKind cases

There is a single exhaustive switch in
Sources/SwiftUIMDCore/MarkdownPreparer.swift. All 27 cases have an explicit
prepared disposition; additive MarkdownSemanticKind.inlineMath/displayMath
are intercepted before that switch. This is code-level semantic coverage,
not proof that every construct has a complete native visual component.
The old NativeMarkdownStyle reader is functional in its previously
qualified scope. The newer SemanticStyleSelection pipeline is opt-in and
not yet wired through the full document/session/attachment dispatch.

| SwiftGFM case | Existing native path / explicit disposition | Remaining native-reader closure |
| --- | --- | --- |
| document | PreparedMarkdownDocument, MarkdownView eager/lazy, ordered placements | Single semantic-style document preparation, cache and paper/reading column |
| blockQuote | NativeQuoteView, recursive native block sequence; logical quote geometry qualified | Apply semantic rail/surface/padding once; nested sequence integration |
| list | NativeListView Grid and recursive items; logical list geometry qualified | Native list placement, indent and inside/outside marker policy |
| listItem | NativeListItem and child placements | Exact item gaps, tight/loose and direct-child trimming |
| taskListItem | Existing read-only symbol; typed checked state; v2 marker candidate | Native marker qualification, same-element policy, checkbox art and accessibility |
| codeBlock | CodeBlockView, source literal/info, optional highlight, rich fence dispatch | Semantic code font/paint/surface, canonical pre padding/overflow and exact highlight binding |
| htmlBlock | Inert DeferredBlockView, rawHTML diagnostic; complete source retained | Intentional safe visible fallback, never execute embedded HTML |
| customBlock | Inert deferred preview; custom diagnostic; complete source retained | Intentional opaque fallback; genuine producer fixture or explicit lack thereof |
| paragraph | Contiguous MarkdownInlineView; native semantic typography/paint/vertical gates | Qualify new horizontal candidate; compose selected style and rich lifecycle |
| heading | Native HeadingView levels 1...6, accessibility heading | Integrate semantic vertical/paint projection and all-level evidence |
| thematicBreak | Native rectangle, accessibility label | V2 semantic foreground and local spacing in document dispatch |
| text | AttributedString/Text | Preserve exact interpreted text, fallback and native reflow in integration |
| softBreak | Prepared soft break, default space / hardBreaks newline | Retain actual parser profile; explicit option witnesses |
| lineBreak | Prepared hard break, newline | Retain in native layout and accessibility |
| code | Inert inline literal; v2 semantic inline solid surface/font | Inline gradient and box geometry currently disclosed deferred; v1 compatibility |
| htmlInline | Inert textual fallback, diagnostic | Never execute; explicit safe diagnostic/accessible fallback |
| customInline | Inert textual fallback, diagnostic; complete source retained | Genuine producer fixture or explicit unavailable; never execute |
| emphasis | Ordered semantic path and italic/explicit role font | Full reader binding; mixed-line metrics limitations |
| strong | Ordered semantic path and weight | Full reader binding; mixed-line metrics limitations |
| link | Destination/title metadata retained; deliberately inert text | NR09C host-authorized activation, accessibility and invalid URL refusal |
| image | Typed resource reference/alt; explicit host-admitted still PNG/JPEG, inline and standalone native image | Conserve exact revision/catalog/style rebind including table cells; existing automatic image traversal omits tables; image role still reserved in canonical profile |
| strikethrough | Native structural strike; semantic decoration receipt | Whole-reader integration; line continuity limits explicit |
| table | Existing native Grid; portable V2 table geometry, row/cell identity and physical alignment qualified | Common measured tracks, row paint once, cell layer, clipping/overflow policy and rich cells |
| tableRow | Header/body row identities and legacy background | Actual odd body ordinal, whole-row paint/stripe and row layout |
| tableCell | Exact column/alignment and inline text, including empty cells | Common measured column track, independent cell surface, physical alignment and attachments |
| footnoteDefinition | Explicit deferredFootnote diagnostic and visible preview | Real native footnotes if required by v1; definition/reference pairing must come from verified producer authority |
| footnoteReference | Explicit fallback label and deferredFootnote diagnostic | Verified reference-to-definition identity, numbering and host navigation; no guessed pairing |

There are six AST cases with deliberate fallback dispositions (HTML/custom
block/inline and two footnote cases). Structural wrappers (document, items,
rows, cells and inline wrappers) are not separate top-level UI widgets.
21 other cases have a native display or structural path, with the
limitations in the table; this is not 21 individually release-qualified
features. Footnotes are opt-in upstream, not one of the default five GFM
extensions. Raw HTML/custom content are not a request to add a WebView
or another interpreter. Full-source conservation is distinct from a
byte-exact preview of opaque backend nodes.

## 2. Swift-MD reading features versus output adapters

Swift-MD Core is a facade over SwiftGFM HTML output. Its published
adapter's reading vocabulary comprises GFM, syntax highlighting,
opt-in inline/display dollar math, math fences and Mermaid fences.
Native reader equivalents:

| Reading feature | Existing consumer path | Closure |
| --- | --- | --- |
| CommonMark and five GFM extensions | Same producer; native block/inline paths above | Profile fixtures; autolinks follow link metadata; tagFilter/unsafe HTML are not native HTML authority |
| Highlighted code fences | SwiftUIMDHighlight, Swift-Highlight 1.1.0; prepared exact text/scopes | Retain analysis key and semantic code palette; unknown/failed code stays literal |
| Inline dollar math | Typed producer math leaf, optional rich artifact and baseline-aware attachment | Preserve semantic paint when explicit bindings replace the fallback; artifact size/mode cache policy |
| Display dollar math | PreparedFormula and NativeRichMathBlockView | Full semantic document lifecycle and native artifact sizing |
| Fenced math | Actual typed fence with info "math" | Retain existing artifact/literal/diagnostic route |
| Mermaid fence | NativeDiagramView from optional Swift-Mermaid 0.1.5 provider | Responsive fit/intrinsic scroll and failure; compare supported diagram types against Swift-MD Pele only by explicit fixtures |
| Host-admitted images | Explicit bounded still raster resources (PNG/JPEG) | Preserve source/revision, alt and aspect, no automatic loading; other formats explicitly out of current profile |

Swift-MD uses KaTeX MathML and Pele SVG through JavaScriptCore/Node.
SwiftUI-MD currently has an optional, historically qualified transitional
Swift-KaTeX 0.2.1 / Swift-Mermaid 0.1.5 offscreen PDF producer and native
artifact display. Visible document views are native; the optional
artifact generators are not a fully native computation stack. NR07C
Swift Math Engine provider switch stays explicitly parked under prior
owner decision. Reopen separately if fully native formula computation
is a first-release requirement. Do not claim identical TeX coverage or
Pele/Mermaid layout parity from matching fence labels. Swift-MD HTML,
XML, normalized CommonMark/plain text/LaTeX/man (SwiftGFM outputs), DOCX,
Typst and EPUB export paths remain the corresponding compiler/export
products, not missing native reading components. SwiftUI-MD should
not import those export or HTML pipelines.

## 3. Producer and policy limits are not silent renderer omissions

- Five GFM extensions: table, strikethrough, autolink, tagFilter,
  taskList. Native typed projection preserves supported grammar;
  no independent claim of GFM-spec conformance. Swift-MD status
  documents known historical published-GFM output differences.
- The exact typed math profile excludes code, image descriptions,
  link destinations/titles and GFM table cells. Table math needs a
  producer capability, not a source scan in SwiftUI-MD; preserve
  dollar text. Unclosed display blocks, unsafe HTML and NUL can
  refuse math-aware parsing. Do not silently run another grammar.
  Native source-driven rich view already exposes failure and retained
  source preview; preserve this behavior.
- Quoted nested task-list limitation documented by NR04: if producer
  emits ordinary item/literal [x], render ordinary item/literal, not a
  fabricated checkbox. Upstream fix is separately versioned.
- Footnote pairing is not established by literal equality: upstream
  definition and resolved reference values may differ. Propose a
  typed producer contract/fixture if admitting real footnotes in v1.
  Until then current diagnostics are an honest fallback, not
  complete footnote rendering. Owner must decide whether opt-in
  footnote display blocks v1; recommendation: close a native
  footnote display gate before calling coverage complete.
- sourcePositions, parse limits, smart punctuation and break options
  retain producer meaning; HTML-only rendering options and output
  width do not automatically become native geometry controls.
- No raw/custom execution, unsafe-link activation, arbitrary image
  fetch or independent Markdown grammar. Explicit authorizations
  and visible failure/refusal preserve the package boundary.

## 4. Style integration is the critical path

The actual canonical style authority (NR09A) has 20 v1 roles, 31 v2
core slots (30 editable; image reserved), and 38 total catalog roles
including five rich and two footnote roles. Do not equate slot
admission with rendering support. Current scope:

- Body/paper, H1...H6, paragraph, strong/emphasis/link, inline
  strike/code: logical and scoped native bridges; paper/read column
  still need full document composition; paragraph horizontal tests
  pending, mixed-line/attachment leading, general justification
  and arbitrary indentation remain declared limitations.
- Quote/list/item/markers/task markers: qualified logical requests;
  native marker candidate awaiting Apple; compound placement not
  wired; no invented counter identity.
- Table container/header row/body row/header cell/body cell: logical
  layers/geometry pass; actual native common tracks and row/cell
  composition remain. V1 retains its explicitly separate legacy
  behavior rather than admitting v2 slots.
- Code block and thematic break need their semantic local style
  projection and existing rich/highlight routes conserved.
- Image/math/diagram/diagnostic/unsupported/footnote roles must not
  gain editable properties without canonical donor admission.

The code shows the primary architectural seam: NativeMarkdownRenderer
and NativeMarkdownRequest still consume NativeMarkdownStyle;
MarkdownView/NativeRichMarkdownView source sessions still invoke this
legacy preparation. NativeInlineTextRenderer.assemble used by new
semantic paint preserves explicit attachments but does not construct
the legacy mathPlan. NativeDocumentImages and NativeInlineMathPresentation
use that plan identity for rebinds. Simply substituting the semantic
text would therefore break automatic math/image binding. Do not
publish such a renderer. Design one semantic rebind plan carrying
the exact selection, preparation and occurrence identity, with
source parsing independent of style/width and producer keys unchanged
when only layout changes. Reproject paint rather than falling back to
legacy styles on a completed artifact. Existing NR08D fixture should
be rerun through actual semantic full-document entry point. In particular,
NativeDocumentImages.prepareImages currently visits only paragraph/heading
and recursive quote/list placements; it skips NativeTableBlock. This is a
real image-binding gap, not the upstream exclusion of math in table cells.
Add positive host-admitted image-in-cell witnesses (and unknown/stale
catalog refusal) to the native table and integrated gates, including
mixed math/image, highlight, diagrams, nested content, appearance,
reflow, failures, source edit and catalog revocation.

## 5. Proposed v1 completion sequence (not accepted capability claims)

| Gate | Exit evidence |
| --- | --- |
| NR09B.6b | Exact original Apple RED and current GREEN, 176 expected methods + 44 PNGs on current B.6b candidate; Linux 111 already PASS |
| NR09B.6c.1 | Native table common tracks, whole-row/cell paint, physical alignment, overflow/empty/rich identity |
| NR09B.6c.2 | Native list/quote recursive placement, task marker states, inside/outside behavior, tight/loose and explicit local spacing |
| NR09B.6c.3 | Semantic code/rule/heading/paragraph and paper/document composition; no double applied spacing; integrated rebind path |
| NR09B.7 | Full semantic document consumer, actual rich-provider and visual regression, current iOS SDK floor and per-role/property matrix |
| NR09C | Reader interactions only: host-authorized links, accessibility/heading/marker/table semantics, error/refusal and navigation; real VoiceOver and keyboard review |
| Footnote decision/gate | Typed producer reference contract and native reader components, or owner-approved explicit opt-in unsupported profile |
| NR09D | Actual semantic cross-renderer comparison against approved contract, documented differences including NR09B-C01; not pixel-identical promise |
| NR10 | Clean immutable dependency selection, public API/DocC/specimen, exact final native/portable/adapter/platform gates, stack merge and release admission separately approved |

No editor interaction (block selection/edit operations, transactions,
focus/IME, undo, persistent anchors, source replacement, cross-block
selection) in this renderer completion work. Revision-scoped IDs
are not edit authority. Editor entry requires stable block-facing
read-only API, source/occurrence conservation, declared capability
boundary, and an independently accepted integrated native reader.
The earlier missing B.4b native RED2 archive remains recorded.
Do not merge, publish, repin or integrate into View Markdown in
this audit. This proposed sequence is reviewable; unresolved product
choices remain explicit rather than silently narrowing v1.
