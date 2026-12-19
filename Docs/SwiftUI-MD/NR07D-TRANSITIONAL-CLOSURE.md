# NR07D — transitional mathematical reading closure

## Owner decision

NR07C is **DEFERRED**, not implemented and not a prerequisite for NR07D,
NR08 or NR09. Keep Swift-KaTeX 0.2.1 and Swift-Mermaid 0.1.5 as the admitted
optional offscreen artifact providers while native Swift Math Engine progresses.
No dependency on the new native engine is introduced. Resume NR07C only after
the physical layout/drawing interface and platform contract are qualified.

## Admitted baseline

NR07B.2 exact local macOS candidate `714dc74d2ac04e3af1e9caa45f2d8385f71c372b`, tree
`423e753e90617aeed2187ab002a661cff70c2862`.
[Independent review](https://github.com/ThorFuchs/SwiftUI-MD/pull/8#issuecomment-7245562488):
archive SHA-256 c9c28565392ae1686812485b9354a3e801f87ba162f5ae24d9ce2968a79e83a4;
58/58 internal hashes, exact 46 portable + 38 native + 5 real adapter methods,
both specimen builds and exact dependency checkout receipts. Source-driven
wide/narrow images 544x392 and 204x516; two visible repeated inline fractions,
display fraction, nested root and Mermaid. Five occurrences, four producer
calls, one hit, one parse. NR06 baseline regression 0 px difference.
Raw HOLD is an inventory glyph mismatch, not a product failure. Current
evidence shows an offscreen real-provider host snapshot and separately
fixture-tested session, not an actual real-provider production session.

## Final functional qualification

- Keep all existing runtime and test source and manifests unchanged.
  Add one macOS real-provider test, through the production
  NativeRichDocumentSession used by NativeRichMarkdownView (testable
  import; no public API expansion). Mixed actual source with inline,
  display, nesting, Mermaid, and invalid plus valid neighboring formulas.
- Light -> dark -> light. Seven occurrences, six ready, one failed, exact
  request identity/appearance on admitted results, delimited source fallback,
  distinct inline attachments, old-key refusal, same revision and native
  preparation. Expected adapter totals: 13 producer attempts (including
  refusal retries), eight hits, ten retained successful artifacts.
- Capture actual full-document light/dark/narrow PNGs and isolated
  display-formula contrast images plus counts. The test runs the production
  session and native prepared-document view; does not claim GUI/task-event
  runtime, broad typography coverage or real-device behavior.
- Correct the qualification checker: explicitly support standard and
  actual Apple Swift Testing marker alphabets; match unique method starts
  and passes to per-target inventory and separate process summaries;
  run negative controls. Never infer acceptance from a sum alone.
- Run complete root (84) and adapter (6) test inventories, both specimens,
  exact pins, source cleanliness and required evidence. Current generic iOS
  Simulator builds of both libraries (actual compiler invocations must
  show both arm64/x86_64 at iOS 18.0 for consumer modules; KaTeX/Mermaid 17.0;
  SwiftGFM no higher than 18.0). Check actual Xcode dependency checkout
  revisions as well as SwiftPM lockfiles. No deployment override.
- On successful independent return review, close NR07 transitional
  functional macOS and iOS SDK gate, with NR07C deferred. Proceed to NR08
  images/highlighting/diagram UX and NR09 semantic styling/interaction.
  Narrow-width heading breaks and small fitted diagrams remain UX topics,
  not new layout changes in this qualification slice.

Release gates remain distinct: full exact consumer Linux job, minimum-OS
macOS/iOS/iPadOS runtimes, interactive GUI and accessibility, immutable
published SwiftGFM release selection, security and resource/performance
qualification. No automatic public release, merge or production repin.
NR07A iOS evidence is historical, not substitute evidence for NR07D.

Run on fresh exact candidate with
`/bin/bash Scripts/qualify-nr07d-macbook.sh <commit>`.
Return archive contains both macOS and iOS SDK evidence; build scratch data
remains outside the archive.

**Status: NOT_RUN.**
