# NR07B.2 — source-driven mathematical Markdown

Owner authorized this consumer slice after NR07A exact local macOS + iOS SDK
qualification at `af6d26ffcfb24106b4dbf657100635c68681f697`.
SwiftGFM PR #15 producer candidate `a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b`,
tree `c8480999303e5a18cda6e9c605a94eb05bfa21f8`, has successful [CI](https://github.com/ThorFuchs/Swift-GFM/actions/runs/46186132841),
[DocC/site](https://github.com/ThorFuchs/Swift-GFM/actions/runs/46186132805) and
[CodeQL jobs](https://github.com/ThorFuchs/Swift-GFM/actions/runs/46186132803).
The CI virtual merge tree matches the candidate tree. This is sufficient for an
isolated consumer experiment, not a claim that SARIF findings have been
independently triaged or that the producer is published. This draft uses an
immutable revision requirement, not a fabricated release tag or a moving branch.
NR07A's exact 1.1.0 pin and existing branches remain unchanged.

## Semantic and cache contracts

- MarkdownMathRecognition is an explicit source request key. Default ordinary
  MarkdownPreparer and MarkdownView retain disabled recognition. The opted-in
  NativeRichMarkdownView defaults to enabled and allows an explicit override.
  MarkdownPreparer dispatches once to the selected whole-document parser.
  PreparedMarkdownDocument records the actual producer mode and table presence.
  A failed strict math parse does not poison the cache or trigger an automatic
  second parse. The rich view shows the error and a bounded source preview;
  the caller can explicitly select ordinary parsing.
- PreparedFormula retains producer literal, delimited fallback and index.
  PreparedInline.mathInline and PreparedBlock.mathDisplay project the typed
  producer semantic view, never custom marker strings, HTML or inferred byte
  ranges. Existing revision/path IDs remain occurrence identity. GFM semantics
  and source bytes are retained. Tables, code and image descriptions follow
  existing producer exclusions; deferred footnotes stay deferred.
- L2 projects typed math, preserving traits, link metadata and exact delimited
  fallback. Display math receives its own native block (provisional code-block
  spacing). Inline formula art uses NR06's existing reservation and TextRenderer.
  Ordinary text styling and inert link policy stay intact. Formula ink/nominal
  size follows the fixed NR07A provider profile; mathematical emphasis, strike
  decoration, per-role font scaling and full style policy are not qualified.

## Publication and artifact lifecycle

- NativeInlineMathPlan exists only for formula-containing text; its UUID
  distinguishes separate native style preparations within one revision. It
  retains the already projected runs and style, not another parser.
- Rich occurrences are collected from native headings, paragraphs, quotes and
  lists plus display math and admitted fences, in document order. Existing
  per-document 32-occurrence/32 MiB PDF budget and provider LRU remain.
- The session admits exact request/occurrence results and valid inline geometry
  and label; it rebuilds only the affected inline sequence outside view body.
  Immutable NativeInlineMathPresentation snapshots select prebuilt Text in body.
  Full request, provider, appearance, generation, revision and plan identity
  guard publication. Pending, failed, mismatched and over-budget occurrences
  retain fallback. Inline failures are retained in resolution records (no inline
  diagnostic UI in this slice). Display failures show a bounded diagnostic.
- Explicit host API prepareInlineMath(bindings:) uses the same preparation
  plan. Host owns appearance/provider admission for explicitly supplied maps.
  No changes to native NR05 parser cache, underlying NR06 geometry or KaTeX/
  Mermaid release pins beyond the typed consumer projection and role admission.

## Acceptance

Root: retain all 74 NR07A methods; add five portable and five native methods
(expected 46 Linux / 84 macOS). Verify typed payload/traits, original bytes,
excluded contexts, cache profile separation, strict refusal, canonical Unicode
keys, automatic mixed-document bindings, wrong source/revision/style rejection,
delayed stale completion, failure and occurrence caps. Adapter: retain four
real-provider tests and add a fifth using actual source dollar formulas and
Mermaid. Capture wide/narrow native document PNGs and math vs fallback PNGs,
exact occurrence count, repeated-art cache hit and one parse. This is an
explicit host snapshot witness sharing the production binder; source-driven
asynchronous session is separately tested using a deterministic fixture provider.
Actual interactive SwiftUI task/GUI, iOS runtime and minimum OS qualification
remain separate. Build both specimens.

Use `Scripts/qualify-nr07b2-macbook.sh <expected candidate commit>` in a fresh
checkout on Swift 6.4.2/Xcode 27.2. Preserve raw results, exact dependency
checkout receipts and checksums. No merge or release authorized. Native Math
Engine provider remains gated on physical layout/drawing and platform admission.

Status: NOT_RUN.
