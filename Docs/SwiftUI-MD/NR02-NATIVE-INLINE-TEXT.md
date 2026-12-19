# NR02 — Native Inline Text Engine

Owner authorized NR02 on 28 November 2026. Stack on the exact qualified NR01 candidate `5e9f8fe3395f05fa38fb588d9abe1a2bd477084d`, not main and not a moving dependency. [NR01 two-platform evidence](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46152118274/attempts/2): 12/12 macOS ARM64 and 12/12 Linux x86_64, exact SwiftGFM 1.1.0 revision `9a4176be3bda0953f4ddb91ec63de77d1ad230fa`. NR01 remains separately reviewable.

## Scope and interface

- Portable `InlineTextProjection` translates existing prepared inline leaves to display runs. Preserve snapshot-local IDs, backend source ranges, inherited traits and parsed link metadata. Normal/default soft breaks become spaces, hardBreaks makes them newlines even if noBreaks is also set; explicit hard breaks are always newlines. This follows the pinned cmark HTML break policy for normal text flow, not CSS whitespace equivalence.
- Plain text/inline code retain parsed literal values. No second Markdown parse, no XML/HTML interpretation, no inferred link targets or byte offsets. Image requests become labeled alt-text placeholders; raw HTML is displayed inertly; custom/footnote placeholders are explicit. No native attachment or remote/local resource loading. Links have inert reference styling only; no clickable Foundation link attribute. No rendered-character selection.
- Apple-only `SwiftUIMD` product: `NativeInlineTextRenderer.prepare(projection, style:)` builds one immutable attributed value with explicit native font and ink; strong -> bold weight, emphasis -> italic, code -> supplied monospaced font, strike -> SwiftUI line style. Custom font face resolution is system-dependent; no synthetic-face/pixel parity promise. Styling and preparation are outside body. `MarkdownInlineView(content:)` displays one native SwiftUI Text; SwiftUI owns wrapping and shaping. No public source-string convenience view until preparation lifecycle is qualified.
- macOS specimen executable: one complete parse, two prebuilt style variants, width and style controls with no reparsing. Only paragraph sequences; the header and shell are specimen chrome, not general block rendering. Run `swift run SwiftUIMDSpecimen` on a Mac. No View Markdown integration.
- SwiftPM manifest exposes native target on Apple SDK build hosts and preserves core-only Linux graph. macOS actual build/test is the first native gate; iOS simulator build, physical iOS, accessibility, general block layout, dynamic style environment, attachments, math, authorized links and performance qualification remain open.

## Acceptance

1. Retain the 12 NR01 tests unchanged; five additional portable tests exercise literal/traits, breaks including option precedence, links/placeholder policy, footnotes, Unicode/identity.
2. Three native attribute tests check explicit font composition, strike, literal preservation, inert links/resources, style change without changing text or IDs.
3. Actual macOS ImageRenderer proof: wide vs narrow frame, same prepared value, nonblank rendered ink, taller narrow text. Store PNGs and size receipt as CI artifact. This is offscreen native rendering, not interactive UX, accessibility or pixel-parity acceptance.
4. Compile the real specimen executable; owner manual visual check remains separate. Both CI jobs verify the exact SwiftGFM release. All NR02 gates begin NOT_RUN; attach observed results to the PR, do not infer from authored tests.

No upstream changes, no package release, no merge; NR03 modular block views follow explicit review.
