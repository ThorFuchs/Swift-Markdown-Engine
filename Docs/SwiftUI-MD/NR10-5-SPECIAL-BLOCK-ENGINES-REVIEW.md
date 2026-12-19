# NR10.5 architecture review: special-block engines

Status: owner decisions recorded 2026-12-10 (§6). No code change yet. It replaces the narrower routing question (`NativeRichProviderRouter`)
raised before the KaTeX retirement.

Owner goals (2026-12-10):

1. SwiftUI-MD is a block-based native Markdown renderer. Some blocks (and
   inline runs) are drawn by dedicated renderers or engines: math, Mermaid,
   later others.
2. The library wires those engines **automatically**. The host does not
   assemble providers.
3. Engines are **on demand and lazy**. A document without a Mermaid block
   never starts the Mermaid engine.
4. The structure must carry future special blocks, not only today's three
   kinds.

## 1. How special content flows today

| Step | Where | Today |
| --- | --- | --- |
| Recognition | SwiftGFM (typed AST) | Typed inline and display formulas; fenced code with an info string |
| Admission | Core `RichArtifactSource(code:)` | Hard-coded `switch`: fence `math` → `.mathDisplay`, `mermaid` → `.mermaid` |
| Kinds | Core `RichArtifactKind` (public enum) | Closed: `mathInline`, `mathDisplay`, `mermaid` |
| Request | Core `RichArtifactRequest` | Kind + exact UTF-8 + appearance + `mathPointSize`; byte limits per kind hard-coded |
| Occurrences | Core `SemanticCompoundCompositionPlan.richOccurrences` | Document order, all kinds in one list |
| Engine contract | `NativeRichArtifactProvider` (public) | One `render(_:) -> NativeRichPDF` for every kind |
| Wiring | Host | `NativeRichMarkdownView(markdown:provider:)` takes **one** provider; `MarkdownView` takes none |
| Execution | `NativeSemanticDocumentSession` step 5 | One sequential loop over all occurrences, bounded count and bytes |
| Identity / cache | Session `RichKey` | Revision + appearance + point size + `ObjectIdentifier(provider)` |
| Fallback | `NativeRichResolution.failed` | Readable source stays visible; failure text retained |
| Code highlighting | `CodeHighlightProvider` (separate protocol) | Whole-document analysis per revision and provider instance; via `NativeCodeHighlightOptions` |
| Images | `NativeImageResources` | Host-admitted bytes; not an engine |

Engine implementations:

- **`LegacyRichProvider` (Rich adapter):** KaTeX and Mermaid. The renderers are
  cheap to construct: the Mermaid `WKWebView` is created on the first render
  (`WebRenderHost`).
- **`SwiftMathEngineProvider` (Math adapter):** a native engine. It creates one
  `HeadlessEngine` per provider instance and runs one detached task per render.
- **Highlight adapter:** the Swift-Highlight producer.

## 2. Findings

**F1: the host has to assemble engines.**
- `MarkdownView` renders no math or diagrams at all.
- `NativeRichMarkdownView` needs exactly one provider instance, and
  highlighting needs another.
- A document with math and Mermaid needs a router that does not exist yet.
- This contradicts goal 2.

**F2: one provider slot for unrelated engines.**
- Math (native, fast, inline-capable) and Mermaid (offscreen WebKit, slow,
  block-only) share one protocol, one queue and one identity.
- The sequential loop makes every formula wait behind a slow diagram.

**F3: the kinds are closed in the public API.**
- `RichArtifactKind` is a public enum.
- `RichArtifactRequest` carries `mathPointSize` for every kind.
- The byte limits are hard-coded per kind.
- Every new block type is therefore a Core public API change plus a session
  change.

**F4: admission is hard-coded in Core.**
- The fence names `math` and `mermaid` are a `switch`.
- A future engine cannot declare which explicit fence it owns.
- Two engines can never compete for the same fence, but only because there is
  no registration at all.

**F5: identity is the object, not the engine.**
- Caching keys on `ObjectIdentifier(provider)`.
- Two views with two provider instances render the same formula twice.
- A shared engine cannot share results across documents.
- The static `revision` strings of the providers are not part of the session
  key.

**F6: laziness exists only inside engines, by accident.**
- Mermaid's `WKWebView` is lazy.
- Nothing in SwiftUI-MD guarantees that an engine is created only when a
  document contains its kind, or that an engine is released after use.

**F7: highlighting is a second, parallel provider concept.**
- Its lifecycle differs for good reasons: it is a whole-document text
  annotation, not artwork.
- But it is wired through separate options instead of the same catalog.

**F8: packaging decides what "automatic" can mean.**
- Engines live in nested optional packages: Rich, Math and Highlight.
- The root cannot reference them, so it cannot wire them by itself.
- Swift has no runtime plugin discovery that we would accept.

What stays sound and should be kept:

- typed recognition in SwiftGFM only;
- explicit admission;
- exact UTF-8 source identity;
- revision-scoped preparation;
- bounded budgets;
- a visible source fallback;
- incremental publication;
- PDF artwork plus geometry and an optional baseline as the drawing artifact.

## 3. Target architecture

Four layers, each with one owner.

### 3.1 Content kinds and admission (Core, portable)

- **`SpecialContentKind`:** an open, `Hashable`, `Sendable` identifier
  (for example `math.inline`, `math.display`, `diagram.mermaid`) instead of the
  closed enum. Each kind declares:
  - its placement: inline, block, or both;
  - its admitted UTF-8 byte limit.
- **Admission table:** an explicit, immutable map from typed source to kind.
  - Typed inline formula → `math.inline`.
  - Typed display formula, or fence `math` → `math.display`.
  - Fence `mermaid` → `diagram.mermaid`.
  - Rules:
    - Exact fence info string only. No aliases, no scanning, no language
      detection.
    - Duplicate claims are refused when the table is built.
- **Placement in the pipeline:** admission is decided at preparation and is part
  of the plan's identity. It is never decided in the view body.
- **Unadmitted content:** a fence without an engine stays an ordinary code
  block. This is today's behaviour.

### 3.2 Engine contract (SwiftUI-MD)

There are two capabilities, not one protocol per engine.

- **Artwork engine:** renders `(kind, exact source, environment)` to the
  existing immutable drawing artifact: PDF, size, and the baseline for inline
  content.
  - It may add an accessibility description; today the fallback is the source.
  - It declares:
    - a stable **engine identity** (for example `swift-math-engine-0.1/tex-opentype-pdf-1`);
    - the kinds it serves;
    - which environment inputs it consumes (appearance, point size; later
      font and scale);
    - its concurrency limit.
- **Annotation engine:** analyses a prepared document into scoped text runs.
  This is today's `CodeHighlightProvider`, under the same identity and
  catalog rules.

The environment replaces the `mathPointSize` field. It is derived from the
resolved style, not chosen by the host per view.

### 3.3 Catalog and lazy engine host (SwiftUI-MD)

- **`MarkdownEngineCatalog`:** an immutable value that maps kind → engine
  **factory**. It holds registrations, never engine instances.
- **Engine host:** a package-internal, process-wide, main-actor or actor owner.
  - It creates an engine from its factory only when the first admitted
    occurrence of one of its kinds is requested.
  - It keeps one instance per engine identity and applies the engine's
    concurrency limit.
  - It may release idle engines, for example after the last document using
    them is gone, or under memory pressure, so WebKit and font resources go
    away.
- **Shared cache:** results are cached by `(engine identity, kind, exact
  source, consumed environment)` across documents and views, with the existing
  byte and count budgets.
- **Session:**
  - It groups the plan's occurrences by kind.
  - It starts only the engines that are actually present.
  - It runs independent engines concurrently. Within one engine, document
    order and limits still apply.
  - It publishes incrementally as it does today.
  - Kinds without an engine keep the visible source fallback.

Laziness has two levels:

- **Runtime:** no engine instance, no WebKit process, no font loading and no
  engine memory until a document needs that kind. This is fully achievable.
- **Link time:** engine code that is linked into the app adds binary size even
  when unused. Only packaging (§3.4) controls that. Swift offers no runtime
  loading of Swift packages.

### 3.4 Packaging: what makes it automatic

The host should add SwiftUI-MD and write `MarkdownView(markdown:)`. Math,
diagrams and highlighting then appear when present. Three structures can
deliver that.

**A. Package traits in the root package (SE-0450, Swift 6.1+)**

- How it works:
  - Traits such as `Math`, `Diagrams` and `Highlighting` are part of the
    **default** traits.
  - Each trait conditionally adds its engine dependency and target.
  - The built-in catalog registers whatever traits are compiled in
    (`#if Math`).
  - Hosts that want less disable traits in their dependency declaration.
- Advantages:
  - It is truly automatic.
  - There is one package and one product.
  - Code a host does not want is not linked.
- Costs:
  - The root manifest names the engines. The Rich, Math and Highlight packages
    become trait-guarded targets of the root package.
  - Mermaid brings offscreen WebKit into the root package's graph, still never
    into the visible renderer. That changes the NR07A rule "root package …
    WebKit-free" and needs an owner decision.
  - To verify in a probe:
    - whether dependencies of disabled traits are still fetched or resolved;
    - Xcode 27 support for selecting traits;
    - Linux with Apple-only engines (`.when(platforms:)`);
    - the effect on the minimum-OS runtime matrix.

**B. Umbrella package**

- How it works:
  - The root stays engine-free.
  - A new package (for example `SwiftUIMDKit`) depends on the root and every
    engine adapter.
  - It installs the default catalog, so its `MarkdownView` is automatic.
- Advantages:
  - No policy change.
  - The adapters stay isolated.
- Costs:
  - Two entry points: core-only and "complete".
  - Disabling a single engine means choosing lower-level products.
  - An extra package to version and qualify.

**C. Host registration**

- How it works: the host writes `.markdownEngines(.standard)` once.
- This fails goal 2 and is listed only for completeness.

**Recommendation: A, after a short probe.** It is the only option where the
plain host code is automatic, unwanted engines are not even linked, and the
catalog stays one concept. If the probe shows that Xcode or SwiftPM handles
traits poorly, B is the fallback. B needs the same catalog and engine host,
so §3.1–3.3 are unaffected by this choice.

## 4. Proposed slices

| Slice | Content | Gate |
| --- | --- | --- |
| R0 probe | Traits on tools 6.4 and Xcode 27: default and disabled traits, resolution and fetch of disabled dependencies, Xcode UI, Linux, runtime matrix. Measure engine start costs (math engine, Mermaid WebKit). | Probe package in CI, written result; no product change |
| R1 Core kinds | `SpecialContentKind`, explicit admission table, environment value; replace the hard-coded fence switch | Same rendering, inventories unchanged, `Docs/API` updated |
| R2 engine host | Artwork and annotation contracts, catalog, lazy process-wide host, engine-identity cache, per-kind concurrency in the session | Tests: an engine is never created without its kind; one instance shared by two documents; math not blocked by a slow diagram; release after use; fallback unchanged |
| R3 engines | Conformances: Swift Math Engine (math), Mermaid (diagrams), Swift-Highlight (annotation) | Existing adapter tests, runtime matrix |
| R4 packaging | A (traits) or B (umbrella); `MarkdownView` automatic; `NativeRichMarkdownView` and host provider wiring retired | Host specimen with zero engine code; disabled-trait build |
| R5 KaTeX retirement | Remove Swift-KaTeX; freeze the KaTeX-specific historical gates as evidence | Remaining gates green; no weakened check |

The project is before its first release, so the public API can be replaced
rather than kept compatible. Each slice updates `Docs/API`.

## 5. Owner addition: views take prepared input

Owner (2026-12-10): the views are already used in a blog editor and blog
viewer. There, a large number of individual views each shows a small piece
of Markdown, often exactly one block.

- The real display views should be initialized with the intermediate
  representation, the already parsed structure.
- A Markdown string stays a convenience initializer.
- Compilation (Markdown → structure) moves out of the view hierarchy, so a
  view update never recompiles Markdown.

### 5.1 Today

| Stage | Input → output | Where it runs today |
| --- | --- | --- |
| Parse and prepare | Markdown → `PreparedMarkdownDocument` (public, immutable, `Sendable`; `MarkdownPreparer.prepare(_:)` or `prepare(parsed:)` from a SwiftGFM AST) | Inside each view: `.task` → session → shared cache actor |
| Style plan | document + style + color mode → composition plan | Each view's own session |
| Native layout | plan + width → native preparation | Each view's own session, per width |
| Special content | occurrences → artwork | Each view's own session and provider |

Consequences:

- **No public view takes prepared input.** `MarkdownView` takes only a
  string, so the host cannot hand over a value it already prepared.
- **Every view instance owns a session.** It prepares asynchronously and
  shows a "Preparing document" placeholder first: N small views mean N
  placeholders and N independent caches.
- **The revision is a random UUID per preparation.** Re-preparing identical
  text yields a new identity, so layout and artwork caches miss, and every
  node ID (`PreparedNodeID` includes the revision) changes with it.

### 5.2 Target

**The prepared document is the view input.** This means
`PreparedMarkdownDocument`, our bounded, immutable, revision-scoped IR, not
the parser-owned SwiftGFM AST. Recognition, admission and limits are
already applied in it, so views never parse and never reparse.

Public views:

- **`MarkdownView(document:)`:** renders a prepared document.
- **`MarkdownView(block:in:)`:** renders one top-level block of a prepared
  document. A host can split a long document into many views (lazy lists)
  and keep document context: endnote numbering, reference definitions and
  revision.
- **`MarkdownView(markdown:)`:** stays as convenience. It prepares through
  the shared cache, outside the body. It is the only initializer that can
  show a preparation phase.

**Preparation belongs to the host's model.** The editor prepares a block
when its text changes, off the main actor, and stores the value. SwiftUI's
diff then skips unchanged blocks, because their values and identities are
unchanged.

**Content-derived revision.**
- The revision becomes a digest of the exact source bytes, the configuration,
  the math recognition mode and the preparer profile version.
- Identical input gives an identical revision. Different input gives a
  different revision, so prepared values stay immutable and revision-scoped
  as AGENTS.md requires.
- Artwork, plan and layout caches then hit across re-preparation, views and
  documents.
- To settle in R2: a collision-safe digest that also works in portable Core
  on Linux (Core has no crypto dependency today).

**No per-view pipeline state.** The style plans (keyed by revision, style
and mode) and the engine results (§3.3) live in shared, bounded,
process-wide stores. A view keeps only its width-specific layout.

**Immediate display.** A view with a prepared document renders in its first
layout pass, without a placeholder. Special content shows its readable
source, or a reserved frame where the geometry is known, until its artwork
arrives.

**Budget test.** A list of hundreds of one-block views proves the claims:
- no parsing in view updates;
- a bounded number of layout preparations;
- one engine instance per engine;
- shared artwork across views.

## 6. Owner decisions 2026-12-10

1. **D1 – Target model accepted:** content kinds, two engine capabilities,
   catalog and lazy engine host (§3.1–3.3) replace the single provider slot
   and the planned router.
2. **D2 – Packaging A:** package traits in the root package, so the engines
   are automatic for a plain `MarkdownView`. NR07A changes accordingly:
   - Mermaid's offscreen WebKit producer may be in the root package graph,
     guarded by a trait.
   - The visible renderer and the semantic IR stay WebKit/HTML-free.
   - The R0 probe must confirm the trait mechanics. If it cannot, it reports
     back instead of silently switching to B.
3. **D3 – Prepared-input views (§5):** views take the prepared document or
   one of its blocks; the Markdown string stays a convenience initializer.

Revised order:

| Slice | Content |
| --- | --- |
| R0 | Trait probe and engine start costs (unchanged) — done, see [NR10-5-R0-PROBE.md](NR10-5-R0-PROBE.md) |
| R1 | Core content kinds, admission table, environment value (unchanged) — done, see [NR10-5-R1-CONTENT-KINDS.md](NR10-5-R1-CONTENT-KINDS.md) |
| R2 | Prepared-input views: `MarkdownView(document:)`, `MarkdownView(block:in:)`, content-derived revision, shared plan store, budget test with many one-block views — done in three parts: [R2a](NR10-5-R2A-CONTENT-REVISION.md), [R2b](NR10-5-R2B-PREPARED-DOCUMENT-VIEW.md), [R2c](NR10-5-R2C-BLOCK-VIEW.md) |
| R3 | Lazy engine host, catalog, engine-identity cache, per-kind concurrency (former R2) — done, see [NR10-5-R3-ENGINE-HOST.md](NR10-5-R3-ENGINE-HOST.md) |
| R4 | Engine conformances: math, Mermaid, highlighting (former R3) — done, see [NR10-5-R4-ENGINE-CONFORMANCES.md](NR10-5-R4-ENGINE-CONFORMANCES.md) |
| R5 | Trait packaging; `MarkdownView` automatic; `NativeRichMarkdownView` retired (former R4) |
| R6 | KaTeX retirement (former R5) |
