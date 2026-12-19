# NR09C.3a — Host-navigated endnote references and backlinks

Owner decision 2026-12-09 (AGENTS.md, NR09C): in-document navigation lets a
reader jump from an endnote reference to its endnote and back. Navigation
strings are localized; that is NR09C.3b.

## Design decision (disclosed)

The renderer owns no vertical scroll view: the host scrolls. A
`ScrollViewReader` inside the content cannot drive a scroll view outside it.
Navigation therefore mirrors the NR09C.1 link authority:

- Every semantic block view carries `.id(NativeSemanticAnchor(blockID:))`.
  A host that wraps its ScrollView in a `ScrollViewReader` can
  `proxy.scrollTo(request.anchor)`.
- `NativeDocumentNavigator` (`@MainActor`, class) has one method,
  `reveal(_ NativeSemanticNavigationRequest)`. A request is either:
  - `.endnote(number:, anchor:)`: from a reference to its endnote;
  - `.reference(number:, ordinal:, anchor:)`: a backlink to one reference.
- **Without a navigator** references stay inert text, and endnotes keep the
  `endnoteNavigationDeferred` diagnostic.

## Contract

- **Core.** `SemanticCompoundCompositionPlan.endnoteTargets` is derived only
  from the validated pinned-producer endnote index. Each target holds:
  - the endnote's definition block;
  - every displayed reference site: run id, containing block and a 1-based
    ordinal, covering paragraphs, headings, table cells and nested
    containers.

  Labels, source text and HTML anchors are never matched.
- **Native.** `NativeSemanticNotes.prepare(navigator:plan:)` is
  revision-scoped:
  - Each reference run gets an opaque `swiftuimd-note://<revision>/<n>/<k>`
    token on its superscript number.
  - Activating a token goes through the presentation's `openURL` action, where
    note tokens are checked before link tokens. Only own tokens reach the
    navigator; anything else falls through to the link router and is discarded
    there.
  - `backlinks(forNote:)` lists one request per actual reference.
  - `reveal(_:)` accepts only this revision's own backlink requests; forged
    ones are refused.
- **Endnote view.** With a navigator, each endnote shows one ↩︎ backlink
  button per reference (numbered when there are several). Accessibility labels
  read "Back to reference 2 of footnote 1" or "Back to reference of
  footnote 1". The `endnoteNavigationDeferred` diagnostic is dropped.
- **Revision and identity.**
  - Notes of another revision throw `.foreignRevision`.
  - The session caches notes per `(revision, navigator identity)`, and the
    prepared native key includes the set of note-token runs.
- **Public API.** `MarkdownView(..., navigator:)` and
  `NativeRichMarkdownView(..., navigator:)`.

## Tests

- Core:
  - `nr09c3PlanDerivesEndnoteTargetsFromTheValidatedIndex`
- Native (macOS):
  - `nr09c3ReferencesStayInertWithoutNavigator`
  - `nr09c3ReferencesNavigateToTheirEndnoteThroughTheHost`
  - `nr09c3EndnotesOfferOneBacklinkPerActualReference`
  - `nr09c3SessionBindsNavigatorPerRevision`
- Test inventories: Core 114 → 115, native 83 → 87.

## Known limitations (disclosed)

- **Moving VoiceOver focus** after a jump is the host's job (for example
  with `AccessibilityFocusState`); the renderer only reports the anchor.
- **Reference numbers** are read as their digit. A per-run accessibility
  label is not available inside one `Text`.
- **Backlink anchors** are the reference's containing block, not the
  inline run.
- **Link colour:** SwiftUI may tint the navigable superscript with the accent
  colour. This is not measured.
- **Backlink labels** are English until NR09C.3b.

## Evidence

- RED `ff324ff`:
  - macOS CI failed exactly the five `nr09c3*` tests: Core 115 with 1 issue;
    native 87 with 5 issues. All other tests passed.
  - Ubuntu failed only the Core test.
  - Disclosure: the RED fixtures did not yet enable the `.footnotes` option.
    GREEN corrected them with `MarkdownConfiguration(extensions: .gfm,
    options: [.footnotes])`, as the existing endnote witnesses do.
- GREEN `6f245ee`:
  - `core (ubuntu-24.04)`: success.
  - `core (xcode-27)`: success. Core 115/115, native 87/87, with all adapters
    and NR08D qualification green.
