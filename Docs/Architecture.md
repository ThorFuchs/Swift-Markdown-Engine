# ADR 0001 · One Markdown document for two execution paths

Accepted target · 2026-12-19 · [Implementation brief](../AGENTS.md)

A document opened in a reader and the same bytes compiled on a server must agree on meaning, source locations and diagnostics under the same profile. A server needs a complete, reproducible result. A reader needs the first visible blocks quickly. Share the semantic decisions and schedule the work differently.

```mermaid
flowchart TD
    S["Source bytes + revision + parse profile"] --> G["SwiftGFM parse"]
    G --> D["Semantic snapshot + ordered occurrences"]
    D --> B["Frozen build for CLI and API"]
    D --> I["Interactive session and block deltas"]
    B --> W["Target writers and publication"]
    I --> U["Native reader and block editor"]
    U -->|source edit| S
    B --> P["Artifact plan by occurrence and target"]
    I --> P
    P --> R["Optional math, diagram and media providers"]
```

Arrows show data flow. Providers return values to the requesting path. Neither a writer nor a renderer owns the session.

## Package boundaries

Use the [Swift-MD manifest](https://github.com/ThorFuchs/Swift-MD/blob/60b6ad0504f86d3de5b660238cdaf683f9bf9fa7/Package.swift) as the first package baseline. Bring the [SwiftUI-MD products](https://github.com/ThorFuchs/SwiftUI-MD/blob/709102a298c91113e6686c49b561762ae74e0011/Package.swift) into this repository as separately importable targets. Keep the existing module names, writer imports, conditional platforms and optional traits working. Test package identity separately from source compatibility. A new URL changes how SwiftPM resolves the package.

| Responsibility | Starting point | Boundary |
|---|---|---|
| Grammar, AST and source spans | [SwiftGFM](https://github.com/ThorFuchs/Swift-GFM/blob/7a6daa21835acf6eb4a67d205d61431b1890b2b7/Sources/SwiftGFM/MarkdownParseProfile.swift) | Remains an independent package. Choose the profile explicitly. |
| Meaning, references and source map | [SemanticProjection](https://github.com/ThorFuchs/Swift-MD/blob/60b6ad0504f86d3de5b660238cdaf683f9bf9fa7/Sources/SwiftMD/SemanticProjection.swift) and [MarkdownPreparer](https://github.com/ThorFuchs/SwiftUI-MD/blob/709102a298c91113e6686c49b561762ae74e0011/Sources/SwiftUIMDCore/MarkdownPreparer.swift) | Both can consume a parse. Factor shared decisions into one portable semantic projection. Prepared blocks are derived views. |
| Revision and editing | [MarkdownDocumentModel](https://github.com/ThorFuchs/SwiftUI-MD/blob/709102a298c91113e6686c49b561762ae74e0011/Sources/SwiftUIMDCore/MarkdownDocumentModel.swift), [source edits](https://github.com/ThorFuchs/SwiftUI-MD/blob/709102a298c91113e6686c49b561762ae74e0011/Sources/SwiftUIMDCore/MarkdownSourceEdit.swift) and [block editor](https://github.com/ThorFuchs/SwiftUI-MD/blob/709102a298c91113e6686c49b561762ae74e0011/Sources/SwiftUIMDEditor/MarkdownBlockEditor.swift) | Portable revision logic below optional Apple views. The host owns files, selection, undo, focus and persistence. |
| Rich content | [ArtifactRequest and store](https://github.com/ThorFuchs/Swift-MD/blob/60b6ad0504f86d3de5b660238cdaf683f9bf9fa7/Sources/SwiftMD/Artifacts.swift) and [occurrences](https://github.com/ThorFuchs/SwiftUI-MD/blob/709102a298c91113e6686c49b561762ae74e0011/Sources/SwiftUIMDCore/SemanticRichOccurrences.swift) | Adapters obtain typed provider results. Keep IO, UI, network and heavyweight providers out of the semantic core. |
| Output | Existing individual writer products | A thin CLI invokes the same API as a library client. Keep SwiftUI out of the headless graph. |

## Invariants

1. Retain the original bytes, digest, revision and parse identity. Keep BOM, CRLF, tabs and Unicode offsets recoverable. Parse a given input once for a shared compilation. Bind headings, links, tables, footnotes, math and diagram languages in one pass over the semantic model. A missing renderer never reclassifies source as plain code.
2. Keep three identities separate. Reconcile a stable block ID across edits. Give every occurrence its own revision, block ID, local ordinal and exact source span. Key reusable work by effective input, mode, context, provider version and requested output. Rendering keys also cover relevant theme, fonts, media digests, width and scale.
3. Establish source order before deduplication or writer traversal. Resolve macros, labels and numbering in that order, including nested blocks and footnotes. Two uses of `\v+1` separated by a redefinition of `\v` must see their respective contexts when macros are enabled. Bind results by occurrence. Keep diagnostics at both source locations even when artwork is shared.
4. Batch compilation freezes source, profile, resources, theme, provider versions and build metadata. Resolve all required dependencies before publishing. Report representation, fidelity, cancellation, missing capability and budget failures separately. A strict build fails atomically if a required result is missing or degraded.
5. The interactive path prepares cheap block descriptors first. Render visible blocks, then bounded prefetch. Buffer incomplete UTF-8 and provisional tails. Validate edits against the base revision. Recompute context until it converges, fall back to a full parse when uncertain and compare to a fresh parse in tests. Cancel obsolete tasks and reject late results by revision and request identity. Never parse in a SwiftUI view body.
6. Treat content, styling and viewport changes separately. A width-only change invalidates affected layout, not the grammar. Reader navigation, accessibility and narration consume the same source map. An active block can show editable source while other blocks stay lazily rendered.

## Compiler targets in migration order

| Target | Semantic contract | Acceptance evidence |
|---|---|---|
| EPUB, default | Map the snapshot to chapters, spine, navigation, manifest and resources. Preserve source/locator data separately from the reading rendition. Share XHTML facilities with HTML. Use Presentation MathML and a declared graphic fallback. | Compare chapter order, anchors, footnote returns, asset closure and source digest. Run EPUBCheck and two independent readers before switching consumers. |
| Typst | Use the [Typst writer](https://github.com/ThorFuchs/Swift-MD/blob/60b6ad0504f86d3de5b660238cdaf683f9bf9fa7/Sources/SwiftMDTypst/TypstWriter.swift) with [SwiftMathTypst](https://github.com/ThorFuchs/Swift-Math-Engine/blob/47fdc46db1fa1d6e52382c0d00e4e15fa4801d01/Sources/SwiftMathTypst/TypstEngine.swift). Emit a project with templates and named assets. | Compile the project with a pinned toolchain, including a formula, a diagram and nontrivial references. Check diagnostics for approximation. |
| DOCX | Emit WordprocessingML directly. A future Math provider supplies native OMML fragments. The writer owns paragraphs, relationships and images. | Check XML and independent import, then edit and reopen in Word. A picture cannot satisfy a native-equation requirement. |
| HTML, ODT and text | Preserve existing products. Use native target structures, MathML where appropriate and explicit loss reporting. | Compare existing fixtures, inspect embedded objects and open ODT in an independent reader. |

EPUB is a publication target and a reusable reading model. DOCX and Typst consume the semantic snapshot directly. Keep generic EPUB package reading, mutation, validation and writing behind a separate format interface. Reuse document styles and archive services. Keep math notation in the math provider and diagram rendering behind DiagramKit. Use injected test providers while an upstream capability is unavailable. Identify these explicitly in results.

## Transition

Migrate on a reviewable branch, preserving source provenance, notices, tests and history where possible. Import one copy of each module. Compare old and candidate packages in separate client builds to avoid duplicate identities. Keep the original repositories usable until external clients qualify the replacement. Track implemented modules, commands and remaining gaps in the implementing change. Update this decision only when a boundary changes.
