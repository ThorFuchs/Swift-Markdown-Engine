# NR09B — native semantic style projection

## Exact intake and first RED gate

Stack on the functionally accepted NR09A candidate
4babff98c147392599e474cac98e4d1143d56929 (tree
ca7420437d423879dd1d9923082a6079cc10ce85). PR #14 remains unmerged.
Canonical authority is its exact pinned ViewMarkdown TB01F3B.3 donor.
Do not regenerate the wire mirror or repin any dependency for this wave.

First slice NR09B.1/.2 is test-first context conservation and explicit
text-declaration provenance. The existing InlineTraits OptionSet remains
a compatibility projection; it cannot distinguish ordered nesting. Add an
outer-to-inner role path directly during typed AST projection, preserve it
through InlineDisplayRun, including link wrappers and cataloged rich
leaves. Image alt text has its own independent label context. Do not
derive roles from source ranges, delimiters, text or another parser.

Derive block/list/table context from existing prepared hierarchy, never
reparse. Body is the text root; paper is a separate surface. Task item is
a structural role with ordinary list-item declarations as its base, even
in v1. Row/cell roles are distinct; profile activation filters style
declarations, not structural identity. No synthetic marker occurrence ID
in this slice. Index is revision scoped; unknown/foreign IDs refuse.
Preserve rich occurrences, exact source bytes, AST table alignment and
read-only task state.

Text declaration ownership covers font, foreground, size, weight and
slant in this first slice. Closest applicable explicit value wins, except
the actual donor's direct list/task/quote paragraph contextual overrides,
property by property. Task style overlays list item; no blind
grandparent override of a paragraph. Table foreground follows row then
cell when explicitly set. V1/v2 activation is explicit; reserved and
outside-profile declarations cannot gain support. Preserve explicit
normal/none/zero in the admitted snapshot. Decoration paint propagation,
relative weight, line leading/alignment, spacing, default/fallback policy
and final computed geometry are not inferred from this provenance API.

The new public boundary in SemanticRoleContext.swift is deliberate RED
scaffolding: empty paths/no declaration owner, never a claimed renderer.
Seven new focused Swift Testing methods expect actual behavior and
exercise genuine prepared input, including typed math, independently
authored admitted semantic values, both profile versions and revision
conservation. No existing test is removed or changed. The independent
NR09A donor witnesses are untouched. Actual donor differential context
witnesses will follow as part of the GREEN context qualification.

Expected RED is compiled and named assertion failures in the seven new
tests, with all preceding root tests passing; a compiler/dependency or
toolchain failure is HOLD, not RED. Run:
    swift test --filter nr09b
    swift test
Retain exact commit/tree, toolchain, named start/pass/fail inventory and
logs. Actual results pending. No native projection, merge or release.

## Subsequent gates

- GREEN context: ordered path conservation, deterministic property-specific
  declaration ownership, exact donor differential witnesses and regression.
- B.3 native fonts/typography: explicit font roster and fallback diagnostics.
- B.4 colors/surfaces: light/dark, solid/gradient orientation.
- B.5 typed lengths/reader adjustments: fixed root rem reference, text size
  scales once; layout does not scale implicitly, explicit geometry policy.
- B.6 compound rendering: lists, tables, quotes, markers and rich conservation.
- B.7 integrated native evidence and per-property support matrix, regression,
  iOS SDK floor and exact source qualification. NR09C interaction and
  accessibility, NR09D actual cross-renderer parity remain separate.

No app dependency, token/default resolver duplication, implicit font or
resource authority, CSS/Typst execution in native rendering, donor
mutation, merge, publication or ViewMarkdown integration. NR07C parked.


## Context GREEN candidate

Implement only the first context/provenance slice. The ordered path is
stored once during typed AST traversal and copied into each display run;
the existing OptionSet/link/source/rich fields stay intact. The display
index does not fabricate marker IDs or index non-displayed alt/opaque
descendants. Explicit rich fences use the existing RichArtifactSource
admission and retain their code fallback role. Both the context index
and the declaration projection are opt-in, outside the parser and view
body. No geometry or appearance projection yet.

Portable RED was observed on Linux Swift 6.4.3, job 141361481912,
58 starts, 51 prior passes, 7 new failures / 47 expected assertions.
Mac hosted preflight remained HOLD. Do not claim GREEN until current
candidate runs and native regression independently qualify.

Known donor discrepancy (NR09B-C01): the accepted native context contract
uses the ordinary list-item declaration as a base for task items, with
explicit task values overriding it. The pinned donor CSS emits
font-family/font-size/font-weight/color/font-style: inherit for absent
task declarations on the same element (higher-specificity task selector).
That can reset the list-item declaration rather than inherit its base.
This slice preserves the accepted native contract and adds an actual
donor CSS emission witness that makes this discrepancy observable.
Do not silently modify the canonical donor, pretend nil task CSS
emission matches the native overlay, or claim computed WebKit parity.
Reconcile as a product/contract decision before NR09D parity acceptance.

The NR09A five donor methods remain unchanged; add two separate
actual-donor methods in the same isolated qualification graph.
Use verify-nr09b-context.py for the updated inventories; the historical
NR09A checker remains exact for its historical candidate.
