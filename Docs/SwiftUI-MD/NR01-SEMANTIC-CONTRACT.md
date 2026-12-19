# NR01 — AST-to-render IR

Pinned SwiftGFM 1.1.0, annotated tag commit `9a4176be3bda0953f4ddb91ec63de77d1ad230fa`. [Actual node catalogue](https://github.com/ThorFuchs/Swift-GFM/blob/1.1.0/Sources/SwiftGFM/MarkdownAST.swift). All 27 cases have a disposition in a single exhaustive projection switch. Coverage here means IR representation, not native visual support.

| AST case | Prepared representation |
| --- | --- |
| document | Prepared document, ordered blocks |
| blockQuote | Quote with block children |
| list | List, backend style/start/delimiter and tightness |
| listItem | Item with raw backend index and child blocks |
| taskListItem | Item with explicit checked/unchecked status |
| codeBlock | Literal/info/optional fence; no execution |
| htmlBlock | Inert opaque literal + diagnostic |
| customBlock | Inert opaque enter/exit markers + diagnostic; complete source retained |
| paragraph | Flat prepared inline runs |
| heading | Level and inline runs |
| thematicBreak | Explicit leaf block |
| text | Text leaf run |
| softBreak | Distinct break token; profile retained |
| lineBreak | Distinct hard break token |
| code | Inline code literal |
| htmlInline | Inert opaque literal + diagnostic |
| customInline | Inert opaque enter/exit markers + diagnostic; complete source retained |
| emphasis | Inherited emphasis trait |
| strong | Inherited strong trait |
| link | Resolved destination/title metadata inherited by runs; not an authorization |
| image | Typed resource reference and prepared alt content; no I/O |
| strikethrough | Inherited strike trait |
| table | Column alignments and ordered rows |
| tableRow | Header flag and ordered cells |
| tableCell | Inline content |
| footnoteDefinition | Backend literal and blocks, explicit deferred diagnostic |
| footnoteReference | Backend reference literal, explicit deferred diagnostic |

## Invariants and deliberate limits

- Source and actual parser configuration are retained. String UTF-8 bytes as supplied remain unchanged; no promise to preserve file encoding not passed to the API. Backend source ranges are optional, inclusive and opaque (not Swift indices, byte offsets or source ownership). Reference definitions may not be standalone AST nodes; complete source is retained and resolved references come from the whole-document parse.
- The source convenience preparation requests source positions and clamps backend input/node/depth bounds to 2 MiB / 100,000 / 64 (including root). Lower caller limits are preserved. Existing parsed input is independently checked against the same projection bounds. These are provisional safety choices and do not bound cmark's internal allocation or wall time. NUL/entity normalization in parsed values is not source fidelity. Explicit typed projection errors replace unexpected structural shapes.
- IDs combine a fresh preparation UUID and structural child-index path. Unique within a projection, not stable across reparses. Never match repeated content by equality or claim editor continuity. No cache yet.
- Inline traits flatten for text layout; leaves retain their own backend source range, inherited link context and traits. Image alt content is separately typed and not a resource loading grant. Wrapper source spans are not edit spans. Empty structural wrappers may emit no inline leaves. No independent inline parser or syntax recognition.
- Raw/custom content is inert. Backend literals/markers are not claimed to be byte-exact excerpts. Consumers must show diagnostic/fallback, and the original complete source remains available. Custom nodes have no admitted runtime fixture constructor in SwiftGFM; switch coverage is not runtime proof of custom-node rendering.
- Footnote literals can be different across definition/reference (e.g. label vs ordinal); no inferred pairing, no native footnote rendering. Mermaid/math fence info remains code metadata. Dollar-math recognition is not in the typed AST and is deferred to a separately qualified upstream contract. No silent conversion to HTML.
- Table row shape is backend-reported; no invented cells in core. List index is raw backend index; ordinal rendering uses style/start and sibling position in later layout. No resource fetch, link opening, style resolution, view construction or selection.

## Test gates

Real parser fixtures: heading/runs, nested traits and breaks, resolved references/images, ordered/nested/task lists, tables, code/rules/opaque HTML, optional footnotes, identity/revision, exact UTF-8 and bounds, existing parse. Tests must run against the exact dependency in CI. Not every construct has native support; actual native visual and accessibility gates start in NR02+.
