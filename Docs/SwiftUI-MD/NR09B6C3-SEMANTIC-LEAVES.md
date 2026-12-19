# NR09B.6c.3 — semantic code, rule and display-math leaves

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9`, based on
main `3fe00ae19d0be91b18bbeac645213f5296c22fd0`. Owner decision 2026-12-09
(see [audit](NR10-AUDIT-2026-12-09.md)): the semantic style is the only native
style; the legacy path is removed after full leaf coverage (NR09B.7).

## Scope

The semantic sequence renderer stops delegating code blocks, thematic breaks
and typed display math to `NativeMarkdownRenderer` for the `markdownV2`
profile. Deferred blocks (raw HTML, custom, footnotes) keep their explicit
legacy disposition until NR09B.6c.4. V1 keeps a new explicit
`.legacyProfile` disposition until V1 retirement in NR09B.7.

- **Code block:** actual indexed role path (`code`, or `code` + `displayMath`
  / `diagram` for typed rich fences); contextual typography, foreground and
  code surface from the admitted snapshot; canonical `code` block spacing
  (pre baseline when no local declaration). Exact literal and info string.
  Disclosed: highlight binding deferred to NR09B.7; rich fence artwork
  deferred to the native math/diagram provider; pre inset not projected
  (fixed 12 pt).
- **Thematic break:** admitted `thematic-break` foreground and required V2
  before/after; full available width, 1 pt rule, accessibility label.
- **Display math:** rich-content role outside the V2 profile, so typography
  and ink are inherited from the actual context; spacing reuses the admitted
  paragraph spacing (disclosed). Exact delimited source shown; artwork binding
  follows the Swift Math Engine adapter (NR07C).

No parse, provider call, resource access, hand-written style value or source
mutation. Preparation failure is atomic like every other semantic leaf.

## Named acceptance

Three new native witnesses in `Tests/SwiftUIMDTests/NativeSemanticLeafBlockTests.swift`:

1. `nr09bSemanticCodeBlockProjectsAdmittedCodeRole`
2. `nr09bSemanticRuleAndDisplayMathUseAdmittedContext`
3. `nr09bSemanticSequenceRendersCodeRuleAndMathWithoutLegacyLeaves`
   (retains `nr09b6c3-leaves.png`)

RED: native inventory 90 → 93; the three new methods fail at the nil
scaffold; all prior methods unchanged; Linux portable 106 unchanged.
GREEN additionally updates the existing
`nr09bIntegratedRecursiveRendererRoutesExactAttachmentsAndRetainsFallbackLeaves`
expectation (code/rule are now semantic; only the raw HTML leaf stays legacy)
and requires the new PNG. No dependency, pin or platform floor change.

## Observed RED

RED `86eca29` did **not** reach the intended RED: the macOS job
([147932716895](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/48195106636/job/147932716895))
failed at test compilation because the witnesses called the internal
`SemanticLocalBlockSpacing` initializer. The fix compares `before`/`after`
fields; no production or assertion change. A valid scaffold RED was therefore
not observed for this slice; GREEN qualification is judged on the fixed head.
