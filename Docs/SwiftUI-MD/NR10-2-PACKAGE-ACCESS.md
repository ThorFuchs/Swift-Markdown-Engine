# NR10.2: renderer internals become `package`

Owner decision 2026-12-09: "NR10.2 mit package". Only the host API stays
`public`. Everything a host does not need becomes `package`: visible to every
module of the SwiftUI-MD package (Core, native module, specimen, tests), not
to other packages.

## Result

| Module | Public types | Public symbols | Before (NR10.1) |
| --- | --- | --- | --- |
| `SwiftUIMDCore` | 47 | 565 | 119 types, 976 symbols |
| `SwiftUIMD` | 16 (plus 2 `View` modifiers) | 67 | 96 types, 499 symbols |

The exact lists are `Docs/API/SwiftUIMDCore.api.txt` and
`Docs/API/SwiftUIMD.api.txt`; CI compares them exactly (NR10.1 step).

### Host API that stays public

- **Views:** `MarkdownView`, `NativeRichMarkdownView`, `MarkdownLayoutMode`,
  `View.nativeImageResources(_:)`, `View.nativeDiagramLayout(_:)`.
- **Preparation:** `MarkdownPreparer`, `PreparedMarkdownDocument` with its
  document model (`PreparedBlock`, `PreparedInline`, lists, tables,
  formulas, images, `OpaqueContent`, `RenderDiagnostic`), `PreparedNodeID`,
  `PreparedDisplayDocument`, `MarkdownPreparationCache` with limits,
  statistics and errors, `MarkdownSourceRequest`, `MarkdownMathRecognition`.
- **Style:** `SemanticStyleSnapshot`, `SemanticStyleSelection`,
  `SemanticStyleContract` (generated wire mirror), `SemanticStyleAdmissionError`,
  `SemanticStylePurpose`, `NativeSemanticPropertyCapability`.
- **Links, navigation, accessibility:** `NativeLinkAuthority`,
  `SemanticLinkOccurrence`, `NativeDocumentNavigator`,
  `NativeSemanticNavigationRequest`, `NativeSemanticAnchor`,
  `SemanticAccessibilityStrings`.
- **Provider inputs:** code highlighting (`CodeHighlightProvider`,
  `CodeHighlightInput`, `PreparedCode*`, `NativeCodeHighlightOptions`,
  `NativeCodeTheme`, `NativeCodeScopeStyle`), rich artwork
  (`NativeRichArtifactProvider`, `RichArtifactRequest`, `RichArtifactKind`,
  `RichArtifactSource`, `RichArtifactAppearance`, `NativeRichPDF`,
  `RichArtifactError`), images (`NativeImageResources`, `NativeRasterImage`,
  `MarkdownImageResourceKey`, `MediaDisplaySize`, `NativeImageAdmissionError`),
  `NativeDiagramLayout`.

The set was derived, not hand-picked member by member: start from the host
entry points and the types that adapter **sources** use, then add every type
named in a public declaration of a kept type (closure over the NR10.1
listings).

### Members narrowed inside public types

These public types keep their identity, but members that only expose
renderer internals become `package`:

- `PreparedDisplayDocument.blocks` (display projections);
- `SemanticAccessibilityStrings.describe(_:)` (three overloads for block,
  inline and table-cell semantics);
- `NativeRichPDF.inlineMetrics`, `NativeRichPDF.inlineAttachment(label:)`;
- `MediaDisplaySize.inlineMetrics`.

### Host paths that are no longer public

- **Explicit prepared-document rendering:**
  `SemanticCompoundCompositionPlan` → `NativeSemanticSequenceRenderer` →
  `NativeSemanticSequenceView`. Hosts render through `MarkdownView` /
  `NativeRichMarkdownView`; the plan and the native preparations are
  internal and may change.
- **NR06 inline attachment API:** `MarkdownInlineView`,
  `NativeInlineTextRenderer`, `NativeInlineText`, `NativeInlineAttachment`,
  `InlineAttachmentMetrics`. It only accepted display projections, which are
  internal now. Inline math and images keep using the same machinery inside
  the views.
- **Display projections and semantic plans:** `BlockDisplayProjection`,
  `InlineTextProjection`, list/table display projections, geometry,
  typography, paint, role-context and sequence plans.

No adapter or qualification **source** used any of these; only tests did.

## Qualification and adapter tests

Tests in other packages (`Adapters/*`, `Qualification/NR08D`, `NR09A`,
`NR09D`) reach internals through `@testable import SwiftUIMDCore` /
`@testable import SwiftUIMD`. SwiftPM builds dependencies with testability
in debug test builds, and a testable import also reaches `package`
declarations (verified with a two-package Linux experiment before the
change). This is a test-only change; no source target imports testably, and
release builds are unaffected.

## How the change was made

Mechanical and checkable:

1. Every `public` keyword whose top-level owner (type or `extension`) is
   outside the kept set became `package`; strings and comments were
   skipped.
2. The five member exceptions above were edited by hand.
3. The new baselines were predicted from the NR10.1 listings (rows of kept
   types minus the narrowed members). For Core the prediction equals the
   compiler-produced listing exactly (565 lines); the native prediction is
   confirmed by macOS CI.
4. Default arguments of the remaining public native initialisers reference
   only public symbols (`.gfm`, `.eager`, `.light`, `.dark`, `.init()`).

## Verification

Local (Linux, Swift 6.4.3), on the narrowed tree:

- `swift build --target SwiftUIMDCore` and `swift test`: 121 Core tests pass;
- `Qualification/NR09A` witness: 18 tests pass with `@testable import`;
- `Adapters/SwiftUIMDHighlight`: 6 tests pass;
- Core symbol listing = baseline (565); `docc convert --warnings-as-errors`
  for the updated Core catalog succeeds.

CI:

- RED `6d1a46c`, run 48337475457: both jobs failed only in the API step.
  Ubuntu job 148422384722 printed the Core narrowing as a diff; macOS job
  148422385738 printed exactly 432 removed native lines (499 → 67) and no
  missing line. Every earlier step passed on both systems, including the
  adapter and qualification tests with `@testable import`.
- GREEN `932b184`, run 48340391484: Ubuntu job 148432885831 and macOS job
  148432886451 passed. "SwiftUIMDCore: 565 public symbols match" (Ubuntu,
  DocC `/usr/share/swift/usr/bin/docc`), "SwiftUIMD: 67 public symbols
  match" (macOS, `xcrun docc`), both with warnings as errors. Test runs on
  macOS: native 99, Core 121, highlight 6, witness 18, plus the rich,
  integrated and math adapter suites (7, 2, 5).

## Limitations

- A baseline is a record, not a stability promise; nothing here is a
  release.
- The native module is compiled only on macOS CI; its listing and the
  native/adapter test suites are confirmed there.
