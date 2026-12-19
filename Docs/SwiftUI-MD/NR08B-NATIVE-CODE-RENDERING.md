# NR08B — native code style projection

Base NR08A exact draft af1ebf6f4ec496c10a343527ee0d53d87f7325bf.
Its hosted CI 46189796746 failed before runner assignment (zero steps).
Do not call NR08A qualified. This separate stacked draft qualifies A+B
together; NR07D functional acceptance remains the historical baseline.
NR07C remains deferred.

## Contract

- Move the existing portable scoped-run carrier and explicit language
  admission rule to SwiftUIMDCore, so the root can consume any explicit
  CodeHighlightProvider without linking Swift-Highlight. The A adapter
  conforms using the same whole-block strict producer and exact range/source
  checks; unchanged Swift-Highlight 1.1.0 pin
  50b0dcf73cb8c27d0d402f52efa1e294cc3d50ee.
- Native admission revalidates revision, occurrence, actual typed fenced
  code role, exact literal UTF-8, language and contiguous run conservation.
  Retain at most the first 32 admitted candidates, 128 KiB literal bytes,
  16384 runs, with per-run scope bounds; refused/missing values stay literal.
  No arbitrary HTML, URL or code execution. Host provider is trusted to
  execute its own analysis; no hard ICU/RSS sandbox claim.
- Explicit NativeCodeTheme supplies base ink, background and scope styles.
  Resolve innermost scope, dot ancestors, then outer scopes. Preserve the
  host code font with optional bold/italic. Native AttributedString must
  conserve exact UTF-8 after conversion, otherwise fall back. Starter light
  and dark palettes are explicit provisional styles, not full NR09 semantics.
- Native code blocks have a preparation-local identity separate from AST
  occurrence identity. Store prepared replacement by that identity only.
  NativeMarkdownDocument retains the immutable already-prepared display
  snapshot (shared value/COW storage) to avoid another parser or projection.
  No new document-source interpretation.
- Analysis identity = document revision + retained provider instance.
  Projection identity additionally includes analysis snapshot ID, native
  document preparation identity and full theme. Separate tasks; generation
  and cancellation guards after async analysis. Persistent session state
  above loading branches retains completed analysis on style-only changes.
  In-flight cancellation can require retry. Width and layout mode do not
  participate. One admitted analysis and one projected native palette per
  session; not a multi-document or global token cache.
- MarkdownView and NativeRichMarkdownView opt in with codeHighlighting.
  Without it, original literal CodeBlockView behavior remains. Explicit
  hosts may prepare and inject immutable NativeCodeHighlightPresentation.
  The view body only selects the prebuilt AttributedString. Rich math and
  Mermaid fences remain on the existing provider/fallback path.

## Acceptance

Root: 48 portable + 41 native methods (89 macOS), including two new
carrier validation and three native scope/theme/stale-completion tests.
Rich adapter: six unchanged real-provider regression methods.
Highlight adapter: four unchanged portable tests + one real macOS
Swift-Highlight/ImageRenderer test. Expected 100 named macOS methods.
The native witness checks actual colored keyword pixels vs plain, exact
source bytes, both themes, wrapping and nested blocks. Archive five
PNG witnesses and counts. A host-prepared snapshot is not an interactive
SwiftUI task/GUI run; the production session is separately exercised with
a deterministic fixture provider. Build three specimens.

Qualification script reuses the exact NR07D per-process checker with the
new inventories, verifies actual SwiftPM pins and clean checkouts before
and after, generic iOS Simulator SDK builds and compiler targets for root,
rich and portable highlight libraries plus Xcode checkout receipts. No
deployment override: macOS 15 and iOS 18 consumer floors unchanged.
Record all stage exits and SHA-256 manifests. Full Linux/root+highlight
qualification, minimum-OS runtime and interactive accessibility remain
separate. No app integration, merge, release, or final producer repin.

NR08C: host-admitted images and diagram UX. NR08D: integrated mixed
rich-document acceptance. NR09: shared semantic styles and authorized
interaction. None is blocked by deferred NR07C.

**Status: implementation candidate; actual compile/test/SDK/visual
qualification NOT_RUN.**
