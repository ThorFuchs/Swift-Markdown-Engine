# NR09B.7b.1 — semantic code highlight binding

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9` (PR #40),
stacked on NR09B.7a. This is the first binding slice of NR09B.7b. Before the
public views switch to semantic preparation, every existing binding (code
highlights, rich artwork, inline math, images) joins the immutable semantic
preparation. This slice does code highlights.

## Binding

- `NativeSemanticCodeHighlights.prepare(_:display:preparation:theme:)` runs
  outside view body. It works for a whole-document or an expanded-focus
  preparation.
- It admits a host-supplied `PreparedCodeHighlights` only for the actual typed
  block inputs of the same revision, in prepared traversal order:
  - explicit fences;
  - raw HTML blocks.
- Inline raw HTML stays a paragraph run.
- Each admitted occurrence passes the existing exact carrier admission
  (`CodeHighlightInput.admits`). Its source bytes must equal the prepared
  semantic literal, and the projected text must reproduce them. Otherwise
  that block keeps its literal.
- Aggregate budgets are 32 occurrences, 128 KiB and 16384 runs, as on the
  legacy path.
- Style authority:
  - The semantic code font, default ink and surface come from the admitted
    style.
  - `NativeCodeTheme` contributes only scope colors and bold/italic.
  - The theme's own foreground and background are not used on the semantic
    path; this is disclosed.
- `NativeSemanticSequenceView` and `NativeSemanticFocusedSequenceView` take an
  optional `codeHighlights`. A value of another revision is refused at the view
  boundary.
- The view reads an exact block ID plus literal match. Legacy environment
  bindings stay cleared.
- The `codeHighlightBindingDeferred` receipt is retired from code and raw HTML
  preparations.
- Raw HTML is highlighted as source. It is never rendered or executed.

## Not in this slice

- Provider lifecycle (analysis task and theme switch) on the semantic path
  joins with the public view switch (NR09B.7b.4).
- Rich artwork, inline math and images are NR09B.7b.2 and NR09B.7b.3.

## Tests

The native inventory goes from 95 to 97:

- `nr09b7SemanticCodeHighlightsBindExactFenceAndRawHTMLOccurrences`
- `nr09b7SemanticCodeHighlightsPaintScopesOnlyWhenBound` (PNG
  `nr09b7b1-highlights`)

These use the embedded canonical default style.

Updated expectations in `nr09bSemanticCodeBlockProjectsAdmittedCodeRole`:

- The swift fence has `[codeInsetNotProjected]`.
- The diagram has `[codeInsetNotProjected, richArtworkBindingDeferred]`.

RED scaffold: no occurrence is admitted. Expected RED: native 97 start, 95
pass, and exactly the two new witnesses fail. Portable is unchanged at 110/110.
No dependency, pin or platform floor changes.

Observed RED (CI run on head `9aed384`): the native build failed to compile
before any test ran. The candidate helper was inserted between the
renderer's `@MainActor` attribute and its declaration, which detached the
attribute. The intended RED test failure was therefore not observed in CI.
The same defect is in GREEN `476c5be`. Follow-up commit `fix:` restores the
attribute and changes no behavior.
