# NR09B.7c.3: public source views use the semantic session

Owner decisions (NR10, 2026-12-09): semantic style is the only native style,
and a style-less `MarkdownView` uses the embedded canonical default.

## Scope

- `MarkdownView(markdown:configuration:style:adjustments:layout:mathRecognition:codeHighlighting:)`
  and `NativeRichMarkdownView(markdown:provider:configuration:style:adjustments:mathPointSize:layout:mathRecognition:codeHighlighting:)`
  take `style: SemanticStyleSnapshot? = nil`. With nil they use
  `SemanticStyleSnapshot.canonicalDefault()` (NR09B.7a). The old
  `NativeMarkdownStyle` parameter is gone from both source initializers.
- Both views render through one internal `NativeSemanticSourceContent`.
  It owns a `NativeSemanticDocumentSession` (NR09B.7b.4) and derives every
  presentation input from the environment:
  - color mode from `colorScheme`
  - width as the whole-point container width measured with
    `onGeometryChange`
  - image catalog from `nativeImageResources`
  - code highlighting from the explicit options (theme by mode)
  - the rich provider (`NativeRichMarkdownView` only)

  Nothing is prepared before a real width is known. A refused style,
  profile or preparation shows the reason and a bounded source preview.
- `MarkdownLayoutMode.lazy` is honored: only the root sequence becomes a
  `LazyVStack`; nested containers stay eager.
- The specimens and the NR08D `IntegratedReader` drop their
  editorial/system toggles and use the canonical default or an explicit
  `SemanticStyleSnapshot?`.
- `MarkdownView(document:)` and the legacy internals remain until
  NR09B.7c.4. `NativeRichDocumentSession` is no longer used by any view.

## Limitations

- Interactive SwiftUI task timing (`.task(id:)`, geometry callbacks) is not
  witnessed by tests. The witnesses cover the request derivation, the
  input derivation and the exact presentation view the content shows.
- The lazy witness compares rendered pixels with eager. It does not
  discriminate laziness itself, which `ImageRenderer` does not expose.

## Tests

Native inventory goes from 106 to 109. New
`NativeSemanticPublicViewTests.swift`:

- `nr09b7PublicViewsBuildSemanticRequestsWithCanonicalDefault`
- `nr09b7PublicInputsFollowColorSchemeWidthAndBindings`
- `nr09b7PublicPresentationRendersEagerAndLazyIdentically`

RED scaffold: the request ignores the host style and the inputs always
select light mode. Expected RED: native 109 start, 107 pass, and the first
two witnesses fail. The lazy witness is expected to pass in RED, because
it is not discriminating (see Limitations). Portable is unchanged at 112.
No dependency, pin or platform floor changes.

GREEN honors the host style and derives the mode from the color scheme.
The native result is confirmed only by macOS CI.

## Observed CI evidence

- RED `575b310` and GREEN `a832b4d` both failed to compile on macOS. The
  cause was the NR09B.7c.2 witness's missing `@testable` import, which is
  outside this slice. Because of this, the RED test failure was not
  observed in CI.
- `6cd05da` (that import fix, containing this GREEN) is green on macOS and
  Linux, including all adapter, specimen and NR08D steps.
