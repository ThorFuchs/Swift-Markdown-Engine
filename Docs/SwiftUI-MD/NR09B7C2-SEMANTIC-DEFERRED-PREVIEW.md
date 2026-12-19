# NR09B.7c.2: semantic deferred preview, no legacy style in the semantic path

This retires the last legacy leaf disposition and the `NativeMarkdownStyle`
dependency of the semantic renderer (owner decision NR10, 2026-12-09).

## Scope

- `NativeSemanticLeafRenderer.prepareDeferred` prepares any deferred leaf as
  an inert text preview. The label is "<kind> · Text preview only", and the
  text is the exact projection preview. It uses the enclosing paragraph
  context's resolved typography and ink and the admitted paragraph spacing,
  with diagnostic `deferredShownAsTextPreview`. The original Markdown is
  retained, and nothing is rendered or activated.
- The sequence renderer emits `.deferred` instead of `.legacy`. The
  `.legacy` case and `NativeSemanticLeafFallbackReason` are removed.
- The `fallbackStyle: NativeMarkdownStyle` parameters are removed from
  `NativeSemanticSequenceRenderer.prepare`/`prepareFocused` and from
  `NativeSemanticReaderNavigation`. Fallback inline runs, such as unrefused
  custom inline content, use the neutral `NativeInlineStyle()` with the
  existing disclosed `legacyFallbackTypography`/`legacyFallbackPaint`
  diagnostics.

## Limitations

- With the current SwiftGFM producer and the V2 profile, a deferred leaf
  reaches the sequence renderer only for producer custom blocks, a refused
  endnote shape or a refused raw-HTML inventory. Markdown source probes did
  not produce one (2026-12-09). The witness therefore prepares the actual
  raw-HTML deferred block directly. The sequence dispatch has no live
  document witness.
- The preview uses paragraph typography. There is no canonical
  placeholder role in the V2 profile (`unsupportedContent` is a
  rich-content addition outside it).

## Tests

Native inventory goes from 105 to 106. New:
`nr09b7DeferredLeafPreviewUsesSemanticParagraphContext` (PNG
`nr09b6c3-deferred-preview`, checked by CI). Two witness loops now match
`.deferred` instead of `.legacy`.

RED scaffold: `prepareDeferred` returns nil. Expected RED: native 106
start, 105 pass, and the new witness fails. Portable is unchanged at 112.
No dependency, pin or platform floor changes.

GREEN implements the preview and removes the legacy disposition and the
`fallbackStyle` parameters. The semantic renderer no longer references
`NativeMarkdownStyle`, `NativeMarkdownRenderer` or `MarkdownBlockView`. The
native result is confirmed only by macOS CI.

## Observed CI evidence

- RED `fb5c9bf` and GREEN `0ec0d4b` both failed to compile on macOS. The
  new witness uses the internal `NativeSemanticDeferredView`, but the test
  file imported `SwiftUIMD` without `@testable`. The fix changes only that
  import. The production code is unchanged. Because of this, the RED
  failure was not observed as a test failure.
