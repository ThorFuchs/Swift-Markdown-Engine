# NR03 — Native standard block views

Owner authorized NR03 on 28 November 2026. Exact qualified base `62cffa61a846f2527ea1adb27eb0a01fb534b2fe` (NR02 #2; 21/21 macOS, 17/17 Linux, actual inline image witnesses). No modification to NR01/NR02 branches, dependency pins, existing test methods or View Markdown.

## Contract

- Portable BlockDisplayProjection consumes a prepared block and actual parser configuration. Preserve ID, backend range, literal code and info, inline runs; never parse again. All block cases exhaustively classified. Headings H1–H6, paragraphs, literal wrapping code and thematic breaks get native views. Quotes, lists, tables, raw/custom blocks and footnotes receive clearly labeled inert semantic text previews, not claimed native rich renderers or exact source excerpts. The complete original source is retained in NativeMarkdownDocument. Rich fence types remain literal code. No I/O or active links.
- NativeMarkdownRenderer prepares a native document or standalone block outside body, using explicitly provided NativeMarkdownStyle. NativeMarkdownDocument retains revision, original source, original diagnostics and placements. MarkdownView(document:) composes prepared blocks; MarkdownBlockView(block:) exposes standalone rendering. Modular internal block views, one Text per ordinary inline sequence. No source-string convenience API or auto-reprepare/cache until NR05.
- Explicit per-level heading styles, paragraph/code fonts and ink, rule ink, fallback surface; standard spacing values are provisional renderer defaults, not final View Markdown style authority. Heading accessibility levels assigned; full AT qualification later. No text selection, resource fetch, highlighting, attachment or code execution.
- Sibling spacing: finite nonnegative 0...4096 pt inputs; default collapsed = max(previous.after,next.before), additive = sum available explicitly. No outer margins, exactly one gap per adjacency. Host owns paper/outer padding/scroll. No claim of general CSS margin collapse, lazy virtualization or exact renderer parity. Eager VStack intentionally scoped to this wave.
- Specimen uses the actual MarkdownView for a single parsed document; two prebuilt style variants and a width slider do not parse or style in body. Full native interaction and visual review are still separate from offscreen tests.

## Acceptance gates

Retain all 17 portable + 4 native NR02 methods. Add five portable tests for block dispatch/metadata, all headings, deferred text, fences/footnotes and spacing. Add four native methods for block preparation, six heading styles and revision identity, exact rendered two-rule spacing (collapsed vs additive), and document wide/narrow/system native ImageRenderer evidence. Expected 22 portable on Linux, 30 combined on macOS. Actual rendered PNGs and size/ink receipt retained with NR02 regressions. Real macOS specimen product must compile. Inspect artifacts rather than treating authored assertions as results. No iOS, actual GUI launch, full a11y, large-document performance, rich native block layout or release acceptance implied.

NR04 implements quote/list/task/table layout separately after review. No merge authorization implied.
