# NR10.5 R2a — content-derived revision

Status: first part of slice R2 (prepared-input views) of
[NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md) §5.2.
R2b adds `MarkdownView(document:)` and the shared plan store; R2c adds
`MarkdownView(block:in:)` and the budget test with many one-block views.

## 1. Change

`PreparedMarkdownDocument.revision` was a random `UUID()` per preparation.
It is now derived from the exact input:

| Input | Encoded as |
|---|---|
| preparer profile | `swiftuimd.prepared/1`, bumped whenever the projection changes for the same input |
| source | exact UTF-8 bytes, never canonical Unicode equality |
| configuration | extension bits, option bits (including the inserted `sourcePositions`), wrap width, the three effective limits |
| math profile | recognition on/off, table-cell policy, SwiftGFM's `containsTablesWithoutMath` |

- **Encoding:** every field is length-delimited or fixed-width, so no byte
  can move across a field boundary unnoticed. The bytes are hashed with
  SHA-256.
- **Revision value:** the first 128 bits of the digest form a version 8
  UUID with the RFC variant, which leaves 122 digest bits.
- **SHA-256:** our own portable implementation (FIPS 180-4) in
  `SwiftUIMDCore`, with no new dependency. Core stays portable to Linux. It
  is an identity digest, not a security boundary.

### Why the parse inputs suffice

A `MarkdownDocument` has only an internal initializer, so only SwiftGFM's
own parse produces one. Within one process (one linked SwiftGFM) its tree
is therefore fully determined by the source, configuration and math
profile. Revisions are process-scoped identities, not persistent keys.

### Consequences

- Identical input gives the identical revision and identical
  `PreparedNodeID`s, so plans, native preparations and artwork keyed by
  revision are shared:
  - across re-preparation;
  - after cache eviction;
  - across views and documents with the same text.
- Different input gives a different revision, so prepared values stay
  immutable and revision-scoped (AGENTS.md).
- Inside one document, repeated text still has distinct occurrence
  identity, because the node path is part of `PreparedNodeID`.

## 2. Contract change in existing tests

Two tests asserted the old contract. They now assert the owner's §5.2
contract instead; their intent (scoped identity) is kept:

- `repeatedTextHasDistinctRevisionScopedIdentity`:
  - repeated text in one document keeps distinct ids;
  - identical re-preparation shares the revision and ids;
  - a changed source (one more byte) does not.
- `cacheAdmissionUsesBothCountAndByteBudgetAndLRU`: re-preparing after
  eviction costs a parse but keeps the identity.

Several tests built a "foreign" document by preparing the *same* text
again and checked that it is refused. With content revisions, a foreign
document must be genuinely different input. These fixtures now append one
newline, which changes the bytes but not the block structure:

- Core: `PreparedCodeHighlightsTests`, `RawHTMLHighlightSourceTests`,
  `SemanticBlockSequenceTests`, `SemanticCompoundGeometryTests` (2),
  `SemanticEndnoteCompositionTests`, `SemanticParagraphHorizontalGeometryTests`,
  `SemanticRoleContextTests`, `SemanticTableGeometryTests`.
- Native: `NativeSemanticPaintTests`, `NativeSemanticTypographyTests`,
  `NativeSemanticVerticalGeometryTests`, `NativeSemanticTableCompositionTests`,
  `NativeSemanticLeafBlockTests`, `NativeSemanticCompoundPlacementTests`,
  `NativeSemanticCodeHighlightTests` (2), `NativeSemanticRichArtworkTests` (2).
- Highlight adapter: `CodeHighlightPreparationTests`.

The refusal checks are unchanged.

## 3. Evidence

Development environment: Linux, Swift 6.4.3.

- **RED:** the new tests did not build without the implementation
  (`cannot find 'SHA256Digest' in scope`). With the implementation but the
  old fixtures, 20 assertions failed. Every one was a same-text "foreign"
  fixture or one of the two old-contract tests, which shows the change
  takes effect.
- **GREEN:** all 130 `SwiftUIMDCore` tests pass. The four new tests:
  - `nr105SHA256MatchesTheStandardVectors`: the empty string, `abc`, the
    448-bit vector, 64 × `a` and 1,000,000 × `a`, plus the padding
    boundaries;
  - `nr105IdenticalInputGivesTheIdenticalRevision`: identical input gives
    the same revision and ids, preparing the same existing parse gives the
    same revision, and the UUID has version 8 with the RFC variant;
  - `nr105EveryInputThatChangesTheResultChangesTheRevision`: changes to
    bytes (including composed vs decomposed Unicode), extensions, options,
    width and math profile each give a different revision;
  - `nr105RevisionFieldsAreLengthDelimited`.
- **Exact inventory:** Core 126 → 130; native 100 (unchanged).
- **Pending on CI:** the native and Highlight adapter fixtures run only on
  macOS, so they are verified by CI.
- **Public API:** unchanged (`SHA256Digest` and `ContentRevisionEncoder`
  are `package`); only documentation comments changed.
