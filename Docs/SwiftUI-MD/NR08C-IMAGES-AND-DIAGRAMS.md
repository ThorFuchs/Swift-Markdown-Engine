# NR08C — host-admitted images and responsive diagrams

Owner authorized work in parallel with NR08A/B MacBook qualification.
Exact base acb56e2a690f38972528f3fe4be9bab1f159d45b, tree
493977af6e5b2b73fcbc8e807d17213032eb7ed7. Keep PR #11 and prior refs
unchanged. No NR08A/B acceptance inferred; reconcile a future base repair
before accepting this stacked candidate. NR07C stays deferred.

## Resource authority and bounds

The portable projection retains image destination, title and flattened
alt text from the typed AST, separate from the inert textual fallback.
MarkdownImageResourceKey uses exact UTF-8 parser-provided destination
bytes, at most 4096 bytes, nonempty. No URL normalization, base directory,
file/network access, data-URL decode or resource locator inference.
Nested alt descriptions do not produce independent requests.
NativeImageResources is immutable and host-owned, scoped to exact original
Markdown source bytes, at most 16 decoded artworks and 32 MiB accounted
decoded row bytes. Replace the catalog to change or revoke resources.
Native style/revision preparation identity protects publication across
new parses and styles. Host owns the namespace and the authority decision.

NativeRasterImage accepts only single-frame PNG/JPEG from admitted data,
up to 8 MiB encoded, dimensions 1...8192, at most 16 Mi pixel metadata,
orientation-adjusted decoded thumbnail no larger than 2048 px longest
side, no enlargement, at most 16 MiB accounted decoded row bytes.
Reject invalid/unsupported inputs; decode explicitly outside body.
These are admission limits, not a hard decoder-time/RSS/security sandbox.
No animated/GIF, SVG, PDF image, network or file loading.

## Native placement and lifecycle

- One unlinked image-only paragraph is a responsive standalone image.
  Fit to available width, intrinsic decoded pixel dimensions interpreted
  as logical points, maximum width 720 pt, no upscale. Alt label retained.
- Images inside text/heading or linked image paragraph remain measured
  inline attachments. Fit within 96x64 pt, no upscale, bottom baseline,
  reject geometry below NR06 minimum. They use existing TextRenderer;
  width changes only reflow Text. Images in tables and deferred footnotes
  are not admitted here; linked images do not activate a link.
- First 32 typed image occurrences in rendered paragraph/heading/list/
  quote hierarchy considered, including missing resources. Others remain
  original fallback. The full source and existing accessibility fallback
  are retained. NativeInlineMathPlan also retains image-containing runs.
  Its math occurrence list is unchanged. Merge current math attachments
  and admitted image attachments in a single native sequence preparation.
  Standalone promotion only occurs on actual paragraph blocks.
- Explicit prepareImages(resources:math:) shares the same binder with
  optional view modifier nativeImageResources. The source-driven and
  explicit-document views use a preparation task keyed by native
  presentation, catalog and current math snapshot identities.
  No decode/parse/attachment reconstruction in body. Pending or wrong
  identity shows math-only and literal image fallback, never old art.
  The separate host-prepared nativePreparedImages API remains explicit.
- NativeDiagramLayout.fit preserves the existing Mermaid PDF fit.
  naturalWidth uses intrinsic vector geometry, with a native horizontal
  ScrollView when insufficient width. Only Mermaid blocks change policy;
  display and inline mathematics remain on NR07 paths. No producer
  invocation, SVG interpretation or raster conversion on resize.
  Zoom, panning controls, copy and actual gesture/VoiceOver acceptance
  remain separate UX work.

## Qualification

Retain previous 100 expected NR08A/B macOS methods. Add 3 portable
and 4 native root methods plus one real rich-adapter method (expected
51 portable + 45 native root, 7 rich adapter, 5 highlight adapter =108).
Portable metadata, opaque byte keys and fit geometry. Native actual
PNG/JPEG decode and refusal controls, mixed math/image composition,
resource revocation, occurrence cap, exact style identity. ImageRenderer
red-pixel geometry for native standalone fit (240x120 at 320pt and
100x50 at 100pt), inline reservation (96x48), and unauthorized fallback.
Real KaTeX/Mermaid production session plus admitted image catalog:
source-driven semantic occurrences and shared explicit native binder,
actual fit/natural PDF snapshots and narrow viewport height. The latter
does not prove interactive horizontal scrolling or capture its visible
content offscreen. Verify no extra provider calls on layout changes.
New specimen uses an in-memory generated PNG; no external media.

Combined MacBook script Scripts/qualify-nr08c-macbook.sh preserves
all previous named inventories, pins, native artifacts, three specimen
and three iOS Simulator SDK builds, effective deployment floors and
checkout receipts. New media PNGs and receipts required. No platform
minimum increase, new package dependency, merge or release. Full Linux,
minimum OS runtime and GUI/accessibility remain separate. NR08D is
integrated rich-document acceptance; NR09 semantic style/interaction.

Status: implementation candidate; actual compile/test/visual/SDK
qualification NOT_RUN.
