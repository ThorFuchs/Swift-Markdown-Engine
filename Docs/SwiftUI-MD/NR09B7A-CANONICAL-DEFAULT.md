# NR09B.7a — embedded canonical default style

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9` (PR #40),
stacked on NR09B.6c.4. Implements owner decision 3 of 2026-12-09 (see
Docs/NR10-AUDIT-2026-12-09.md): one generated, donor-verified canonical
default resolved-wire snapshot for a style-less view. No hand-written defaults
and no second resolver.

## Donor and generation

- Donor: ViewMarkdown `814c00c56b3421c07452d524c970527357b70158` (PR #113,
  TB01F3B.3). This is the same pinned donor revision as NR09A, so the wire
  vocabulary is unchanged. `DocumentThemeProfile.swift` and
  `ReaderThemeCSSProjector.swift` keep their NR09A blobs.
- Canonical default: the shipped built-in
  `ThemeStudioBuiltins.coverageDefault`, named "View Markdown Default ·
  Coverage v2". It has ID `00000000-0000-4000-8000-000000000108`, revision 1,
  and the markdownV2 profile with 31 roles. ViewMarkdown's own
  `DocumentThemeResolver.resolveSaved` resolves it to light and dark modes.
- `Qualification/NR09B7` is qualification-only. It compiles exact donor copies:
  - `ViewMarkdownPublication`: the profile model and the CSS projector.
  - `ThemeStudioCore`, `DocumentThemeResolver`, `SurfaceStudioCore`,
    `ScaleLibraryCore` and `SurfaceMeshCore`.
  - The only non-donor file is `main.swift`. It resolves the default and
    writes the Encodable wire with sorted keys.
- `Scripts/generate-nr09b7-canonical-default.py`:
  - Checks the source inventory and every Git blob.
  - Builds and runs the donor executable.
  - Generates `Sources/SwiftUIMDCore/SemanticCanonicalDefaultWire.swift`: the
    bytes, the donor revision and their SHA-256.
  - `--check` compares the generated file byte for byte. CI runs it on Linux
    and macOS.
- Production Core embeds only those bytes. It never links the donor graph.

## Core API

- `SemanticStyleSnapshot.canonicalDefault()` admits the embedded bytes through
  the ordinary `SemanticStyleSnapshot(encodedTheme:)` validation, with purpose
  `.saved`. It throws instead of trapping.
- `SemanticStyleSelection.canonicalDefault(mode:)` returns that snapshot in the
  requested appearance, with no adjustments.
- `SemanticStyleSnapshot.canonicalDefaultDonorRevision` gives provenance.

The donor's diagnostic is conserved: a dark-mode `table.header-cell`
low-contrast warning.

## Disclosed limits

- ViewMarkdown main (`75ce3843`, 2026-12-04) differs from this donor:
  - Its resolver hard-codes the markdownV1 profile.
  - Its profile blob changed.
  Adopting it would be an explicit contract review, so it is not adopted here.
- `MarkdownView` does not yet use the default. Public view wiring is NR09B.7b.
- V1 refusal and legacy removal are NR09B.7c.

## Tests

Two portable tests, so the portable inventory goes from 108 to 110:

- `nr09b7EmbeddedCanonicalDefaultIsAdmittedMarkdownV2`
- `nr09b7CanonicalDefaultComposesEveryBlockInBothModes`

RED scaffold: `canonicalDefault()` throws `.malformedTransfer`. Expected RED:
portable 110 start, 108 pass, and exactly these two fail. This was observed
locally on Linux with Swift 6.4.3. The native inventory is unchanged at 95. No
dependency, pin or platform floor changes.

GREEN admits the embedded bytes once per process. Locally on Linux with Swift
6.4.3, portable passes 110/110 and the generator `--check` passes.

## Observed CI evidence

- RED `076d1d7` and GREEN `87c3ed7` were pushed together, so CI did not
  run on RED alone. RED was observed only locally, as stated above.
- GREEN `87c3ed7`: macOS and Linux both green, including the generator
  `--check` step "Verify embedded canonical default style".
