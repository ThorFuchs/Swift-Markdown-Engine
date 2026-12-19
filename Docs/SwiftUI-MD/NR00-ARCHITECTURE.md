# NR00 — SwiftUI-MD architecture baseline

Owner direction, 28 November 2026. Independent of View Markdown implementation branches. Source: [View Markdown ED-01 / PR #117](https://github.com/ThorFuchs/ViewMarkdown/blob/d676b1bb9430e907c2b4a89c3cbe114e7e78c012/docs/editing/ADR-ED-01-DOCUMENT-FIRST.md) and [native rendering study](https://github.com/ThorFuchs/ViewMarkdown/blob/d676b1bb9430e907c2b4a89c3cbe114e7e78c012/docs/editing/ED00-NATIVE-RENDERING-STUDY.md). This package owns rendering, not editing or document persistence.

## Decisions

1. Repository/package SwiftUI-MD; public future view module SwiftUIMD. Portable foundation product SwiftUIMDCore. The first slice compiles only the core; no placeholder UI API.
2. Whole-document SwiftGFM 1.1.0 AST -> immutable typed prepared block/inline model -> native SwiftUI views. Preserve raw source and backend positions; neither AST nor IR is write authority. No runtime XML/HTML reparse, duplicate Markdown parser, per-block WebKit or parsing in body.
3. Module-level native block dispatch and a native contiguous text pipeline. Inline formatting is prepared as leaf runs with inherited traits and link metadata. Keep images as typed requests; no I/O or implicit link authorization. Code info/fence metadata is preserved; no rich fence execution.
4. Distinct source parsing/preparation, style/environment projection, and rich artifact/layout caches. A future cache binds exact UTF-8 input, configuration and dependency/profile identity; revision UUID + structural path are snapshot-local identities, never content fingerprints or edit grants. No cache implemented in NR01; prove reuse and invalidation in NR05.
5. Native block views, explicit style values and a bounded rich artifact provider; host resolves Document Style and resources. Math uses our Swift Math Engine after exact API qualification. For inline attachments, native Text reserves measured space, with baseline-aware native drawing/overlay only if proven. No hard runtime or memory guarantee from third-party renderers.
6. No custom rendered text selection, character geometry selection coordinator, cross-block partial selection, or clipboard reconstruction. Later editor selects whole blocks in its container; native source field owns text selection and IME. Link activation and accessibility remain required. Existing View Markdown readers are unaffected.
7. Separate semantic capability from native display acceptance. Every upstream AST case has an explicit disposition, including inert raw/custom nodes and optional footnotes; unsupported native rendering must produce visible diagnostic/source fallback. No math-recognition heuristic added.
8. Keep the package independent of View Markdown, SwiftData, library, narration, editor and Style Studio. The initial minimum platforms macOS 15/iOS 18 and Swift tools 6.0 are provisional compatibility choices, not a native platform-support claim.

## Reference study

[Textual 0.5.0 system overview](https://github.com/gonzalezreal/textual/blob/0.5.0/Contributor%20Documentation/System%20Overview.md), [TextBuilder](https://github.com/gonzalezreal/textual/blob/0.5.0/Sources/Textual/Internal/TextFragment/TextBuilder.swift), [BlockVStack](https://github.com/gonzalezreal/textual/blob/0.5.0/Sources/Textual/Internal/StructuredText/BlockVStack.swift), [Table](https://github.com/gonzalezreal/textual/blob/0.5.0/Sources/Textual/Internal/StructuredText/Table.swift). Adopt lessons: native Text, modular layout, aligned markers, measured attachments and bounded caching. Deliberately retain explicit structural IR instead of document-wide AttributedString, our GFM parser rather than Foundation's Markdown parser, our math/highlight stack and explicit resource authority. Do not reproduce rendered selection overlays. No Textual code copied.

## Evidence boundary

NR00 architecture and NR01 initial code candidate are in this PR. Exact dependency resolution and tests must be observed before acceptance. No native UI tests, release or app integration.
