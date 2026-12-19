# NR08D — integrated rich-document qualification

Owner authorized this separate sprint while preceding qualification runs.
Exact base `fcdcc25ece81630258c3b07c4a2bcf0225709375`, tree `53521a28445131d5f1b6e8aa9559203a5d25844a`.
NR08A/B and NR08C are implementation candidates, not accepted gates.
NR07D is the historical functional math baseline. NR07C remains deferred.

## Boundary

The qualification-only local package in `Qualification/NR08D` consumes
SwiftUIMDCore, SwiftUIMD, SwiftUIMDRich and SwiftUIMDHighlight together.
It adds no external package or production API, changes no runtime source,
existing manifest or test, and does not integrate View Markdown.
Use Swift tools 6.4, Swift language mode 6, macOS 15 and iOS 18.
The temporary exact SwiftGFM producer revision and all three published
provider pins remain unchanged. The combined dependency closure must
resolve exactly these four external identities.

## Document fixture and invariants

- A single authored source contains heading, emphasis, inert link,
  literal inline code, task list, table, nested quote/code, two
  highlighted languages, unknown language fallback, two repeated inline
  formulas, display math, nested math, invalid formula beside valid
  math, one standalone image, one inline image sharing a paragraph with
  mathematics, one unadmitted remote-looking image and Mermaid.
- Image artwork is generated as PNG bytes by the fixture; no external
  resource lookup. Exact source bytes and occurrence identities remain
  the authority. All prepared highlights retain complete code UTF-8.
  Unknown code, missing images and refused formula remain visible.
- Real LegacyRichProvider and CodeHighlightPreparation, driven through
  the production rich, code and image sessions, share the existing native
  document. Prepare an image-only snapshot, then math+image, then highlight
  for that same loaded document. Verify
  both providers' attachments coexist, nested code and math remain intact,
  the original task/table structure is conserved and link metadata does
  not activate a URL.
- Light to Dark keeps the semantic revision and native preparation;
  changing to the system style keeps the revision but makes a new native
  presentation. Completed syntax analysis is retained, native palette
  projections are rebuilt. Expect seven rich occurrences (six admitted,
  one intentional refusal), three mixed inline attachments, one standalone
  image, two highlighted code blocks, two native document builds, one
  analysis attempt, three native code projections, 13 rich producer
  attempts and eight artifact cache hits after these transitions.
- Revoke the image catalog while retaining current math and highlighted
  code; old image publication becomes unavailable. A second test edits
  source bytes and verifies new occurrence/revision identity, old catalog
  refusal even for the same destination, new explicit catalog admission,
  new code analysis, new formula result and old highlight rejection.
- Render actual native prepared-document images at 640pt and 240pt,
  plus dark, revoked-image and isolated highlighted code witnesses.
  Verify green artwork/colored code pixels, narrow reflow, loss of green
  artwork on revocation and retained highlighting. Archive source fixture,
  PNGs and actual counters. Independent visual inspection remains required.
  This directly exercises production sessions and common prepared binders;
  it is not automated interactive SwiftUI task/gesture/VoiceOver proof.

## Public consumer specimen

`IntegratedReader` uses only the existing public source-driven API,
and compiles as a single combined library product for iOS Simulator.
`SwiftUIMDIntegratedSpecimen` gives a real macOS reader with Dark, System
style, Lazy blocks, Edit source, Images, Highlight, Natural diagrams and
width controls. The host prepares/replaces the exact-source catalog in
a task, never in view body. Use it for separate interactive acceptance;
a build is not a claim the GUI has been exercised.

## Acceptance

Preserve 51 portable + 45 native root, 7 rich adapter and 5 highlight
adapter test methods. Add two integrated real-provider test methods
(total 110 macOS expected). Verify all four lockfiles, actual clean
external dependency checkout identities, four specimen builds, four
generic iOS Simulator library builds, actual compiler triples for
the combined graph on ARM64 and x86_64. No deployment target override.
Retain prior PNG/receipt requirements and all exact named test groups.
The NR08D receipt verifier checks fixed counters and PNG headers;
it does not replace independent pixel/visual review.

Run from a fresh exact checkout:
`/bin/bash Scripts/qualify-nr08d-macbook.sh <commit>`.
For a focused combined consumer run:
`swift test --package-path Qualification/NR08D`.

If preceding qualification exposes a repair, reconcile it explicitly
into this stacked candidate and repeat the affected tests. A successful
local integrated return closes the functional NR08 profile only after
independent review of the prerequisite evidence. Linux exact-source,
minimum-OS runtime, interactive GUI and accessibility, final dependency
release pins, security/performance/release acceptance remain distinct.
NR09 semantic Document Styles and authorized interaction remain separate.
NR07C stays parked. No merge or publication.

**Status: implementation/qualification candidate; actual build, test,
visual and iOS SDK execution NOT_RUN.**
