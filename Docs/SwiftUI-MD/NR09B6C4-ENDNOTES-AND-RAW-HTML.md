# NR09B.6c.4 — native numbered endnotes and raw HTML source

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9` (PR #40),
stacked on the qualified NR09B.6c.3 head `e574c2cc0f411b171cee4d85f7c96e781b43a33f`.
Implements the owner reader-closure decisions of 2026-11-30 (numbered endnotes
by default; raw HTML as source only) within the 2026-12-09 retirement plan.

## Portable (Core)

- `SemanticRoleContextIndex` indexes actual footnote-definition bodies in the
  `body > footnote` context and exposes the validated `SemanticEndnoteIndex`
  (pinned-producer root suffix, canonical decimal reference numbers) and the
  exact `RawHTMLHighlightInventory`, both revision-checked. A refused shape
  leaves notes deferred (nil), never guessed.
- `SemanticCompoundCompositionPlan` admits a validated root-suffix definition
  as `.endnote(number:sequence:)` and composes its retained body sequence
  (nested quotes/lists included). Otherwise the visible deferred leaf stays.
- `SemanticTypographyProjection.endnoteReference` scales the actual contextual
  typography by a fixed 75 % (footnote-reference role is outside the profile;
  disclosed reader policy).

## Native

- Endnotes: number gutter (fixed 2 em, disclosed) plus the retained body
  sequence rendered by the same semantic renderer at the remaining width.
  Endnote bodies are not focus or navigation targets. No section heading or
  separator yet; reference/backlink activation belongs to NR09C (disclosed).
- References: an admitted reference shows its resolved number as superscript
  text (75 % size, fixed baseline offset) in its contextual ink; unadmitted
  references keep the literal fallback.
- Raw HTML blocks (V2): exact typed literal in code typography, ink and code
  surface; actual `unsupported-content` role path retained. Highlight binding
  deferred to NR09B.7. Never rendered, executed or activated. Inline raw HTML
  keeps its existing literal fallback. Custom blocks keep the legacy preview.

## Named acceptance

Portable: `nr09bEndnoteContextIndexesBodiesReferencesAndRawHTML`,
`nr09bCompositionAdmitsNumberedEndnoteSequencesAndReferenceScale`; updated
`nr09bCompoundCompositionRejectsForeignFocusAndRetainsAtomicFallbacks`
(the definition is now an admitted endnote).

Native: `nr09bSemanticEndnotesRenderNumberedBodiesAndSuperscriptReferences`
(`nr09b6c4-endnotes.png`), `nr09bSemanticRawHTMLBlockShowsExactSourceInCodeTypography`
(`nr09b6c4-raw-html.png`); updated
`nr09bIntegratedRecursiveRendererRoutesExactAttachmentsAndRetainsFallbackLeaves`
(raw HTML is now a semantic source leaf) and
`nr09bSemanticSequenceRendersCodeRuleAndMathWithoutLegacyLeaves` (its fixture's
raw HTML block now counts as `.rawHTML`, legacy count 0).

Inventories: portable 106 → 108, native 93 → 95.

RED scaffold: the context index admits neither endnotes nor raw HTML.
Expected RED: portable 108 starts, 105 passes, exactly the three named
portable failures (observed locally on Linux, Swift 6.4.3); native 95 starts,
92 passes, exactly the three named native failures. GREEN restores admission
and requires both PNGs. No dependency, pin or platform floor change.

Observed RED (CI run 48201240926, head `7ba6f6e`): native 95 starts, exactly
the three named native failures; portable 108 starts, exactly the three named
portable failures.

Observed first GREEN (CI run 48201314856, head `4a67ff9`): portable 108/108;
native 94/95. The wave 1 leaf witness still expected its raw HTML block to be
a legacy leaf. The RED scaffold had not updated it, because without admission
the block correctly stayed legacy. The follow-up commit updates only that
expectation; no runtime change.
