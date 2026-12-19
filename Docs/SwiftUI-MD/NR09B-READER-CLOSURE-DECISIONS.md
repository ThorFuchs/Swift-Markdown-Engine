# NR09B reader closure — owner decisions, 2026-11-30

Base: B.6c.1a exact portable GREEN 0ac404f2c3fda2d0e24b62a3788259ecd0030072
(tree 8ff212002e11ee99bfbf4c9c3060ac63d7ce2770); Linux 94 core + 4
highlight + 17 donor = 115 PASS (job 141885453529). Native B.6b
qualification remains open on PR #16. No merge, release or repin.

Owner explicitly expands the first native reader release closure:
raw HTML as syntax-highlighted source, native numbered footnotes,
images and math in tables, and recursive native list/quote composition
with structural Semantic Zoom. Keep editing/selection/transactions
out of this package wave. These are separate capability gates, not
claims of current support.

## Semantic Zoom is a structural lens, not text scale

One ordered sequence of direct blocks per container level. Quote is
one parent block with its own sequence. A list is one parent block,
with an ordered set of item-owned sequences; each list item keeps its
actual ID, ordinal, state and children. Nested compounds remain single
blocks at their immediate level. A table is atomic at the block level;
its row/cell structure remains separate, cell inline content is not
a synthetic paragraph. Actual footnote definitions have their own
retained block sequences. No flattened descendant list, reparsing,
new source IDs, editor selection/focus state or persistent anchors.

Index root preserves the actual prepared root order, including actual
definition blocks at its end. Reader body/endnotes partition is a
separate endnote projection. Expose sequence identity, parent,
container block, direct blocks, child sequences and breadcrumbs.
A focused reader can later use the same style, context, provider and
revision when showing any sequence; ancestor styling is not reset
by zoom. Reading width/zoom is independent. Foreign revision refuses.
Native list/quote rendering will consume the same direct hierarchy.

## Footnotes: numbered endnotes by default

Actual pinned producer a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b:
[blocks.c process_footnotes](https://github.com/ThorFuchs/Swift-GFM/blob/a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b/Vendor/GitHubCMark/src/blocks.c#L465-L542)
assigns indices in reference visitation order, replaces reference
literal with decimal index, sorts definitions by index and appends
referenced definitions to the root. Unresolved references become
literal text. [html.c](https://github.com/ThorFuchs/Swift-GFM/blob/a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b/Vendor/GitHubCMark/src/html.c#L422-L456)
uses superscript numbers, endnote section, multiple return links.
[Actual example](https://github.com/ThorFuchs/Swift-GFM/blob/a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b/Examples/HTML/08-footnotes.html).
This is a pinned backend contract, not general GFM semantics;
footnotes are opt-in. The existing public Swift AST definition
literal is label, reference literal is number. For this exact pin,
validate a contiguous root definition suffix and canonical decimal
reference numbers in range; map number to actual suffix definition
identity. Do not equate reference/definition literals, parse source
markers or rendered HTML, or match by content. Keep explicit refusal
for unexpected shape; future producer revision must requalify or
expose a typed relation. Preserve actual reference IDs, definitions
and body block order; use per-occurrence backlinks (no promise of
cmark HTML anchor-string equality). Display references in text as
superscripts, endnote block sequences at document end, optional local
preview later. No invented user-visible navigation grants. Actual
native UI/links and accessibility follow NR09C.

## Raw HTML: source only

Actual htmlBlock and htmlInline nodes become literal source candidates.
No HTML rendering even with allowUnsafeHTML, WebView, DOM, script
execution, URL activation or I/O. Swift-Highlight's XML grammar
(pinned 1.1.0) is the explicit syntax analyzer; no auto-detection
or fabricated fenced code. Validate exact backend literal bytes,
actual ID/revision, language and bounded complete runs. Preserve
full Markdown source separately; backend literals are not claimed
byte-exact source slices. On refusal/disabled provider show literal
source in code typography. Inline HTML remains inline, block HTML
a block. Custom nodes remain opaque fallback. This initial portable
gate creates the typed input/admission; real adapter analysis and
native presentation/rebind are separate GREEN qualification work.

## Tables and rich content

V2 shared track allocation is now portable GREEN. Native table
preparation must accept exact cell inline paint and explicitly
admitted attachment map, measure shared column tracks and row
heights, paint table/row/cell layers once, preserve all columns with
horizontal overflow, retain physical source alignment and empty cells.
Allow admitted image-in-cell (legacy automatic image traversal omits
tables), and typed inline math in cells once producer supports it.
Image and formula art share occurrence-based attachment binding;
no URL or TeX inference in renderer. Table cells are inline scope:
initial math support is inline only, not display blocks inside GFM cells.

Pinned SwiftGFM math bridge explicitly refuses table_cell parent
because table splitting/unescaping occurs before inline recognition.
Simply removing the guard would break TeX source-spelling guarantees.
Need separate upstream RED/GREEN contract for cell-local math
(including pipe escape/origin mapping, code/link/image exclusions,
raw-pipe delimiter behavior and ordinary GFM regression), then
authorized exact producer pin review. No second grammar in SwiftUI-MD,
no treating dollar text as a typed formula. Typed footnote refs and
images are already supported by the actual table AST. Keep current
literal cell math behavior until qualified upstream support. Native
cell attachment path should not reject a genuine typed formula when
such a producer is admitted. No automatic upstream change or repin.

## Qualification

Six new portable methods: hierarchy/foreign/endnote sequences,
numbered endnote identity and table/quote refs, raw HTML source
inventory and exact highlight admission. Nil scaffolds deliberately
RED. Expect 100 portable starts (94 prior PASS, six exact RED).
No previous tests, dependency pins, donor or native production
renderer changed. Hosted Apple toolchain HOLD is distinct. After RED,
implement portable projections, then actual highlighting and native
table/list/quote components and integrated lifecycle. Owner-authorized
local Apple runs may be batched but must retain exact RED/GREEN
evidence. No editor or application integration.


## Portable RED observed / GREEN candidate

Exact RED head 37655578ad344ed733885a4a15bddbbf663f4916, tree
e03ea55d2cabc5201031a843871c89afbc847a40, Linux job 141890507542:
Swift 6.4.3, build 30.33s, 100 unique starts, 94 prior passes and
exactly six new scaffold failures (six issues), 0.865s. No duplicate
or missing starts. Hosted Apple remains unqualified. The native
table RED has not run. GREEN implements the three portable contracts
only. Footnotes use validated actual root suffix and canonical numeric
literals from pinned cmark, displayed occurrence backlinks, typed
retained children; no invented anchor identity. Structural zoom
indexes immutable direct sequences and breadcrumbs without flattening.
Raw HTML inventory/admission retains typed literal bytes including
table cells/endnotes and rejects mismatched source/grammar/identity
or incomplete scope runs. Actual adapter analysis/native HTML display
not implemented by this commit. All prior tests and six RED methods
unchanged; no pins/donor/native renderer change. Expected 100 root
+ 4 highlight + 17 donor = 121 Linux executions. Apple inventory
71 remains pending; no native acceptance, merge, app/editor integration.
Separate Swift-GFM draft PR #16 introduces opt-in decoded cell math
RED contract on exact typed AST producer; current consumer pin unchanged.

## Raw HTML producer slice

Tests-only RED candidate 63dd783eaeff41a40191d188a1afb243f87ecc28: two adapter witnesses (typed raw HTML
in root, paragraph, table and retained endnote; shared occurrence/input
budget across fences and HTML). This candidate changes only portable
analysis: one bounded typed input traversal and the pinned Swift-Highlight
XML grammar, exact admission and shared limits for real code fences and
raw HTML. Code fences in retained endnote bodies also enter the same
bounded traversal. No generated fences, auto-detection, extra resource
authority, new dependencies or native UI claims. The original source and
the existing revision-bound provider carrier are conserved. RED execution
and GREEN execution must be verified independently. Native presentation,
table attachments, recursive composition and focus navigation remain
separate Apple qualification gates.
