# NR08A — portable syntax highlight projection

Base NR07D `6fb317ed7f1c76f43ff59b3fb7ea5a6c67ff19ec` (tree
`30b488a295169cc6a6d1a74e61acb846467ff958`), independently accepted local
macOS + iOS SDK evidence: 90 test methods, two specimen and two iOS SDK
builds, 72 internal hashes, qualification exit zero. [Acceptance](https://github.com/ThorFuchs/SwiftUI-MD/pull/9#issuecomment-7245729745).
NR07C remains deferred and nonblocking.

Use the actual Swift-Highlight 1.1.0 strict whole-block API (tag resolves
to `50b0dcf73cb8c27d0d402f52efa1e294cc3d50ee`).
Producer manifest requires tools 6.1, with macOS 15/iOS 18 declarations;
consumer tools 6.4, same OS floors. No producer modification or repin
of the existing SwiftGFM, KaTeX or Mermaid dependency. Separate local
adapter isolates optional dependency resolution, not a compiler-version
workaround. No change to the previous root or rich manifest/runtime/tests.

Contract:
- Accept existing PreparedDisplayDocument without parsing again. Traverse
  typed code blocks in document order, including quotes/lists. Admit only
  a single ASCII language token in actual fences, case-insensitive aliases
  delegated to the highlighter. No auto-detection; exclude math/mermaid.
- Validate exact producer source, ordered UTF-16 scalar ranges and illegal
  status. Preserve every plain gap and scope stack. Reconstruct exact UTF-8;
  reject a mismatch rather than dropping or normalizing code.
- Results keyed by existing revision/occurrence ID and exact code literal and
  language. No new edit authority or source slice. Failures remain literal.
- Actor-owned producer, bounded 32 considered blocks, 16 KiB per block,
  128 KiB attempted source, 4096 producer tokens per block, 32 scopes/token
  and 128 bytes/scope, 16384 admitted runs per batch. These are admission
  bounds, not hard ICU execution time/RSS guarantees. No analysis in body,
  no code execution, URL loading or HTML interpretation.
- Four new portable tests: Unicode and scoped/plain run conservation,
  alias and fence exclusions, nested/revision identity, input/occurrence
  bounds. Exact producer and consumer tests/builds remain NOT_RUN.
- NR08B uses these runs to prepare native AttributedString code outside
  body, without reanalysis on theme/width changes; explicit style and
  lifecycle keys, actual light/dark/width evidence. NR08C admits host-owned
  image artifacts and diagram UX; no automatic external resource access.
  NR08D qualifies the integrated rich reading path. NR09 maps the full
  semantic Document Style and accessibility/authorized interaction contract.
  Do not claim native syntax highlighting or images from this portable slice.

Qualification: Swift 6.4 macOS/Linux adapter tests, exact dependency
receipts, prior root/rich regressions at the integrated boundary. Native
platform/GUI/runtime evidence and final release gates remain separate.
