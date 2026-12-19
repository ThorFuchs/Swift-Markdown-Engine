# NR10.5 R1 — open special-content kinds and explicit admission

Status: slice R1 of [NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md)
§3.1. It follows the R0 probe ([NR10-5-R0-PROBE.md](NR10-5-R0-PROBE.md)).

## 1. Change

| Before | After |
|---|---|
| `RichArtifactKind`, a closed public enum (`mathInline`, `mathDisplay`, `mermaid`) | `SpecialContentKind`, an open value with an `id` (`math.inline`, `math.display`, `diagram.mermaid`), a `placement` (`SpecialContentPlacement`: inline, block) and a `utf8Limit` |
| Hard-coded fence switch in `RichArtifactSource.init?(code:)` (`math`, `mermaid`) | `SpecialContentAdmission`: one immutable table from typed source (`typedInlineFormula`, `typedDisplayFormula`, `fence(name)`) to kind; `RichArtifactSource.init?(code:admission:)` |
| Request limit `mermaid ? 32768 : 16384` | the kind's declared `utf8Limit` (standard kinds keep 16384 / 16384 / 32768) |
| Typed formulas were always special | typed formulas are special only when the table names them |
| — | `View.markdownSpecialContentAdmission(_:)`; default `.standard` |

### Admission rules

- `SpecialContentAdmission.standard` is exactly today's behaviour:
  - typed inline formula → `math.inline`;
  - typed display formula → `math.display`;
  - fence `math` → `math.display`;
  - fence `mermaid` → `diagram.mermaid`.
- `SpecialContentAdmission.none` admits nothing: every fence stays code,
  every formula keeps its delimited fallback.
- A fence matches only when its whole trimmed info string equals the
  rule's name exactly. No aliases, no case folding, no extra words, no
  detection, no source scanning. Indented code is never admitted.
- The table is refused when it is built if:
  - two rules claim the same source (`duplicateSource`);
  - a fence name is not a single info word (`invalidFence`);
  - a kind's placement does not fit its source (`placementMismatch`),
    for example an inline-only kind for a fence.
- `adding(_:_:)` extends a table with the same refusals.

### Where admission is decided

- **Preparation.** `SemanticCompoundCompositionPlan.prepare(_:selection:admission:)`
  takes the table. `SemanticRoleContextIndex` derives the code roles from it:
  an admitted `math.display` fence is display math, any other admitted fence
  is a diagram, everything else is code. The plan exposes `admission`.
- **Rich occurrences and native leaf preparation** use the plan's table.
  A display formula's artwork identity is nil when the table does not admit
  display formulas.
- **Session.** The table is part of `NativeSemanticPresentationInputs`, of
  the plan cache key and of `sameDocument`. Changing it prepares a new plan
  and never shows the old one. The view body only reads the environment
  value, as it already did for the other inputs.
- **Renderer checks** that compared against the closed enum now use what the
  kind declares:
  - inline metrics: inline placement;
  - diagram presentation: the diagram role;
  - `NativeDiagramView`: is only built for diagrams.

## 2. Unchanged

- Rendering with the default admission: same occurrences, kinds, limits,
  roles and fallbacks.
- **Highlighting.** `CodeHighlightLanguage.explicit(for:)` still excludes the
  fences of the *standard* table, whatever a host admits. Annotation engines
  (R2–R4) revisit this.
- **Adapters.** `SwiftMathEngineProvider` and `LegacyRichProvider` refuse
  kinds they do not own:
  - `SwiftMathEngineProvider` throws `unsupportedKind(kind)` for anything
    but math;
  - `LegacyRichProvider` throws `RichArtifactError.invalidRequest` for
    anything but math and Mermaid.
- **No new rendering capability.** A custom kind is only identified and
  admitted; it renders only once an engine for it exists (R2+). Until then
  its occurrence fails visibly, or stays readable without a provider.

## 3. Evidence

Development environment: Linux, Swift 6.4.3.

- **RED:** with the new tests and no implementation, the root test build
  failed (`cannot find type 'SpecialContentAdmission' in scope`).
- **GREEN:** all 126 `SwiftUIMDCore` tests pass on Linux, including the
  five new ones:
  - `nr105KindsAreOpenValidatedIdentifiers`
  - `nr105StandardAdmissionKeepsTheExistingExactFences`
  - `nr105AdmissionTableRefusesAmbiguousOrMisplacedClaims`
  - `nr105PlanOccurrencesAndRolesFollowTheAdmission`
  - `nr105RequestLimitIsTheKindsDeclaredLimit`
- **Native session (macOS CI):**
  `nr105SessionAdmissionIsPartOfThePlanIdentity`.
  - With `.standard`: three occurrences (inline, display, Mermaid).
  - With `.none`: a new plan, no requests, no artwork, the same portable
    revision.
- **Existing tests:** migrated mechanically only.
  - `RichArtifactSource(code:)` → `(code:admission: .standard)`.
  - `run.richSource` → `run.richSource(admission: .standard)`.
  - Exhaustive kind switches gained a `default`.
- **Public API:**
  - `Docs/API/SwiftUIMDCore.api.txt` regenerated from the symbol graph; the
    Linux `check` passes.
  - `Docs/API/SwiftUIMD.api.txt` gains `View.markdownSpecialContentAdmission(_:)`.
  - The Core DocC catalog curates the new types and builds with
    `--warnings-as-errors`.
- **Pending on CI:** SwiftUI compilation and the native session test run
  only on Apple platforms, so they are verified by the macOS CI jobs and
  the minimum-OS runtime matrix.
