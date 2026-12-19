# NR07A — transitional rich artifact bridge

Owner authorized interim Swift-KaTeX and Swift-Mermaid integration while native Swift Math Engine migration continues. Base NR06 `cb0e1adc51f29c837f0892976b4d1fd20cced13c` (65/65 local macOS tests; full hosted/Linux matrix HOLD). No previous refs, parser or root manifest pins changed.

## Producer audit

- Swift-KaTeX 0.2.1, exact revision `0a4b542ae56954bc0ab21c85fe3c3949428cf497`: KaTeXRenderer.render -> PDF, size, measured top baseline; bundled KaTeX 0.19.1.
- Swift-Mermaid 0.1.5, exact revision `7b5d315c8c3232808f190e85b31b1513508cbe9a`: MermaidRenderer.render -> PDF, SVG, size and bottom baseline; bundled Mermaid 12.3.0.
- Both use Swift tools 6.4, Apple platforms and hidden WKWebView, not standalone JavaScriptCore. Bundled resources, nonpersistent storage and HTTP(S) blocking; no general sandbox or hard memory guarantee. No visible per-block WebView or SVG/HTML interpretation. Both manifests now require Swift tools 6.4+ by owner decision; nested local adapter pins releases separately for dependency isolation. Declared macOS 15/iOS 18 floors unchanged; see PLATFORM-POLICY.md.
- Native Math Engine main `a0fc4882d5b866b83f9884cc4d637986a5a5fcec` has FormulaMetrics and DisplayList contracts but not an installed complete native pipeline. No draft dependency. SwiftGFM 1.1.0 dollar math is an opt-in HTML stream, not typed AST nodes. No second grammar or image-slot masquerading in production.

## Consumer contract

Exact UTF-8 + kind + light/dark ink + point size. 16 KiB TeX, 32 KiB Mermaid, size 1...128. Producer versions fixed per adapter instance. Actual fenced AST code with exact trimmed info math/mermaid only; literal is the parsed backend value, not inferred original byte slices. Preserve whole Markdown. NativeRichPDF validates one-page PDF, finite positive media box, size 1...4096 points, baseline 0...height and at most 8 MiB. Canvas draws it natively. Inline ascent = top baseline, descent = height minus baseline, subject to NR06 limits. PDF envelope is not native advance/inkBounds; no invented math axis. PDF is first concrete carrier, not final provider ABI.

NativeRichMarkdownView reuses MarkdownPresentationSession and native block hierarchy. Sequential asynchronous batch, first 32 rich occurrences, 32 MiB admitted per-occurrence PDF budget. Binding by revision/occurrence and exact source; generation, cancellation, full request and provider identity protect publication. Width/layout not producer keys. Literal fallback and applicable diagnostics retained. Host opt-in only.

LegacyRichProvider owns private upstream renderers and exact-byte LRU (16 entries / 16 MiB PDF). At most two concurrent requests; failures not retained by adapter. Upstream caches separate, hosts rotated after 16 calls when idle. KaTeX's Swift String key uses canonical equality; persistent hosts receive NFC-only input, non-NFC uses a fresh host without changing source bytes. Budgets not RSS limits; no concurrent coalescing claim. Fixed font/ink policy provisional. Automatic dollar math remains unavailable. Explicit image-slot fixture only tests NR06 with real art. NR07B typed recognition and NR07C native provider remain open. Mermaid fences pulled forward from NR08.

## Qualification

Root: three new portable, six new native methods; all 65 earlier methods retained (expected 41 Linux, 74 macOS). Nested adapter: four real Apple methods for KaTeX inline/display, Mermaid, invalid formula, native block and explicit NR06 drawing. Capture PDF/PNG/metrics and compile rich specimen. Verify exact dependency resolution. Swift 6.4 and working WebKit content process required. Root hosted CI does not qualify nested package. No merge, release, full GFM math, actual native engine integration, iOS, GUI/VoiceOver, performance or resource-sandbox claim. Qualification begins NOT_RUN.
