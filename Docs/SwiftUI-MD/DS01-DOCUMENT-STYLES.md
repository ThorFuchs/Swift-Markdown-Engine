# DS01 — DocumentStyles as the one stylesheet

**Owner decision 2026-12-18:** DocumentStyles (Swift-DocStudio) is the one
semantic stylesheet of every view of a MarkDocs document: the native reader
and block editor (this package), the Continuous view (CSS), the pages
(Typst), diagrams and math. Concept: MarkDocs project document “Ein
Stylesheet und Block-Rendering”.

## What changes here

- New portable product `SwiftUIMDDocumentStyles` (Linux-buildable):
  - `DocumentStylesBridge.snapshot(_:)`: `ResolvedTheme` → `SemanticStyleSnapshot`
    in the markdown-v2 profile, value for value. Properties the native
    contract doesn't have for a role are left out; reserved slots stay empty.
    Revision 0 (unsaved) is admitted as `working`.
  - `RichContentStyle`: the style of rich-content artwork in one mode (math
    font, ink, size; diagram font, ink, palette, background, alignment,
    maximum width, spacing; image and caption), with `styleIdentity` and
    `artworkKey` for caches.
- Root dependency on Swift-DocStudio (`DocumentStyles` only), minor-compatible
  from 0.8.0 (NR01). CI resolves it once 0.8.0 is tagged.

## One role list (2026-12-24)

`SemanticStyleContract` no longer has its own copy of the vocabulary. Its role,
property and value names are type aliases of the DocumentStyles types, so a role
exists in one place. `SemanticRoleSupport.swift` holds what only the native
renderer knows: profile membership, activation and `nativeProperties`, the
properties the snapshot admits. They are the DocumentStyles properties with two
named lists of differences:

| Role | A theme sets it, native text ignores it | Admitted natively only |
|---|---|---|
| Strikethrough | decoration (the renderer draws the line) | font, size, weight, slant |
| Inline code | | slant |
| Table | foreground (rule color) | measure |
| Table header and body row | | foreground |
| Table body cell | alignment | |
| Inline and display math | font (artwork reads `RichContentStyle`) | |
| Diagram | font, foreground, size, palette (as for math) | |
| Footnote | | weight, slant, surface |
| Footnote reference | | font, slant |
| Renderer diagnostic, unsupported content | | weight, slant, leading, before, after |

The figure caption and the five alerts have no native projection yet. Text
decoration stays a type of its own without `line-through`. Tests fix the
admission per role and fail when a listed difference no longer exists.

## Limitations (follow-up slices)

- Fonts: `ResolvedSemanticStyle.fontFamily` (new, optional) carries any
  family by name, with the closed vocabulary entry as its generic fallback;
  the native font plan uses the named family when it is installed. The wire
  contract is hand-maintained from DS01 on; the NR09A generator byte check
  is retired in CI.
- The NR09A donor mirror and NR09B7 canonical default still exist; the
  style-less `MarkdownView` default moves to a DocumentStyles built-in in a
  later slice, which retires the donor scripts.
- Artwork providers don't yet read `RichContentStyle`; the diagram style
  needs `DiagramRequest.style` in Swift-DiagramKit.

## Verification

Linux, Swift 6.4.4, against Swift-DocStudio `claude/project-thread-8p0abi`
(6bfe573) through a local mirror tagged 0.8.0: `swift test --filter
SwiftUIMDDocumentStylesTests` — 5 tests pass, full Linux root run 154 + 5
with `verify-nr09b-context.py root` passing; every built-in theme and Reader
preset passes the snapshot's own admission.
