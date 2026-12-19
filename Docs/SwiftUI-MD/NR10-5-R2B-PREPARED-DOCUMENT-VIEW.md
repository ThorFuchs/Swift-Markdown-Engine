# NR10.5 R2b — prepared-document view and shared plan store

Status: second part of slice R2 (prepared-input views) of
[NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md) §5.2,
built on the content-derived revision of
[NR10-5-R2A-CONTENT-REVISION.md](NR10-5-R2A-CONTENT-REVISION.md).
R2c adds `MarkdownView(block:in:)`, immediate display without a
placeholder and the budget test with many one-block views.

## 1. Change

### Public API

```swift
MarkdownView(document: PreparedMarkdownDocument,
             style: SemanticStyleSnapshot? = nil,
             adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
             layout: MarkdownLayoutMode = .eager,
             codeHighlighting: NativeCodeHighlightOptions? = nil,
             links: (any NativeLinkAuthority)? = nil,
             navigator: (any NativeDocumentNavigator)? = nil)
```

- The host passes a document it already prepared, for example the editor's
  own preparation. The view never parses it again.
- `MarkdownView(markdown:)` stays as the convenience initializer. It
  prepares the source through the session's preparation cache, outside the
  view body, as before.
- Configuration and math recognition come from the document itself, so the
  initializer has no such parameters.
- `Docs/API/SwiftUIMD.api.txt` and the DocC article "Rendering documents"
  are updated in the same commit (NR10.2).

### Session

- `SemanticMarkdownRequest` carries the optional prepared document.
  Requests compare their source request, style, adjustments and the
  prepared document's content revision.
- With a prepared document the session neither parses nor touches the
  preparation cache. It makes the display projection in `load`, once per
  content revision, never in a view initializer or body.

### Shared plan store

- `SemanticPlanStore` holds semantic plans by key: content revision,
  style, adjustments, colour mode and special-content admission.
- With the content-derived revision, equal keys mean equal plans, so every
  view of identical input shares one plan, whichever document or view it
  came from.
- Views share one process-wide store (`SemanticPlanStore.shared`). A
  session made without a store gets a private one, so existing session
  tests keep their exact counts.
- The store is bounded to 64 plans; the least recently used plan leaves
  first. A view keeps the plan it holds, so eviction never invalidates a
  presentation.
- Per view remain only the width-specific native preparation and the
  host bindings (images, links, highlighting, artwork).

## 2. Tests

Contract change in an existing test: the rich adapter's
`actualLegacyProviderRunsProductionSessionAcrossAppearanceAndRefusal`
switches light → dark → light in one session. It now expects two plan
builds instead of three, because the plan store still holds the light plan
when the session returns to it.

Two native tests (macOS), inventory 100 → 102:

- `nr105PreparedDocumentInputNeverParsesAndSharesOnePlan`:
  - two independent preparations of identical text have the same revision;
  - two sessions with prepared input do zero parses in their caches;
  - both show the prepared revision, share one plan (one build, one hit)
    and keep their own widths (480 and 300 points);
  - another colour mode builds another plan; changed text gives another
    revision and another request.
- `nr105PlanStoreIsBoundedAndLeastRecentlyUsedLeavesFirst`: 65 distinct
  plans keep 64; the touched first plan stays; the least recently used
  plan is rebuilt.

## 3. Verification

- Linux (Swift 6.4.3): Core tests and the Core public API check are
  unchanged by this slice. The SwiftUI target does not build on Linux.
- The native tests, the SwiftUIMD public API check and DocC run in CI on
  macOS (xcode-27, macOS 15 runtime) and the iOS 18 simulator runtime.

## 4. Limitations

- `MarkdownView(document:)` still shows the placeholder on its first
  frame, as the markdown initializer does; immediate display is R2c.
- The plan store is main-actor isolated, like the sessions that use it.
- Native preparations are still per view; sharing them across views of
  equal width is not part of R2.
