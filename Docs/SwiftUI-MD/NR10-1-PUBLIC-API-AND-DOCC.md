# NR10.1 — Public API baseline and DocC

First slice of NR10 (`Docs/NR10-AUDIT-2026-12-09.md`, wave 7). It changes
no runtime code and no public API. It adds:

- a checked baseline of the current public API;
- DocC catalogs for both modules;
- a measured proposal for narrowing the API, which needs an owner
  decision.

## Public API baseline

`Scripts/public-api.py` lists every public symbol of a module from its
Swift symbol graph, one line per symbol (path and declaration), sorted.
Compiler-synthesized conformance members are left out. The listing
includes the module's extension graphs (`Module@Other`).

| Module | Baseline | Where it is checked |
| --- | --- | --- |
| `SwiftUIMDCore` | `Docs/API/SwiftUIMDCore.api.txt` (976 symbols) | Ubuntu CI |
| `SwiftUIMD` | `Docs/API/SwiftUIMD.api.txt` (499 symbols) | macOS CI (needs the Apple SDK) |

The CI step "Public API baseline and documentation (NR10.1)" works as
follows:

- It builds the module in a fresh scratch directory with
  `-emit-symbol-graph`, writes the listing to the evidence directory, and
  compares it exactly with the baseline.
- An intended API change updates the baseline in the same commit. Any
  other difference fails CI.

## DocC

| Catalog | Content |
| --- | --- |
| `Sources/SwiftUIMDCore/SwiftUIMDCore.docc` | Landing page and the article *Preparing documents* |
| `Sources/SwiftUIMD/SwiftUIMD.docc` | Landing page and the article *Rendering documents* |

The same CI step converts each catalog with the toolchain's `docc`
(`xcrun docc` on macOS) and `--warnings-as-errors`. A broken symbol link
therefore fails CI. There is no new package dependency: no swift-docc
plugin is added.

## Measured surface (main after NR09E)

- **Core:**
  - 119 top-level public types and 976 public symbols in total;
  - adapters use 13 types;
  - the native module uses 60;
  - 53 types are used by neither, only by tests or qualification packages.
- **Native:** 499 public symbols under 193 top-level paths, measured by
  the first macOS run. The paths include extensions of Core and SwiftUI
  types (for example `SemanticMarkdownRequest`, `View`). Most of the
  surface is renderer machinery: `NativeSemantic…` preparations,
  placements and geometry (e.g. `NativeSemanticSequenceBlock` alone has
  19 public members).

| Core types | Count | Examples |
| --- | --- | --- |
| Used by adapter packages | 13 | `CodeHighlightProvider`, `CodeHighlightInput`, `PreparedCode*`, `PreparedDisplayDocument`, `PreparedNodeID`, `RichArtifactRequest`, `MarkdownImageResourceKey` |
| Used by the native module only | 53 | projections, geometry, typography, paint, role context, sequence plans |
| Used by neither | 53 | `PreparedBlock`, `TableDisplayProjection`, `SemanticBlockSequenceIndex`, `SemanticEndnoteIndex`, `BlockSpacingPolicy`, … |

## Proposal for owner decision: narrowing (NR10.2)

Swift's `package` access level makes a declaration visible to every module
of the same package, but not to other packages. `SwiftUIMD` and
`SwiftUIMDCore` are in one package, so the renderer's internals do not need
to be `public`.

1. **Host API stays public and is documented.** Proposed members:
   - preparation: `MarkdownPreparer`, `PreparedMarkdownDocument`,
     `PreparedDisplayDocument`, the cache with its limits, request,
     statistics and errors;
   - style: snapshot, selection, contract wire types, adjustments and
     admission error;
   - `SemanticAccessibilityStrings`;
   - link occurrences;
   - the inputs for image, attachment, highlight and rich artwork;
   - `PreparedNodeID`;
   - the native entry points: `MarkdownView`, the prepared-document
     renderer and view, link authority, navigator and `MarkdownInlineView`.
2. **Renderer internals become `package`.** This covers projections,
   geometry, typography and paint plans, role context, sequence plans and
   native per-block preparations.
3. **Effect.** The 0.1.0 contract becomes much smaller. Renderer internals
   can change without breaking hosts. The baselines record every removal
   exactly.

**Risk.** The separate qualification packages use Core internals:
`Qualification/NR09A` uses 20 Core types and `NR09D` uses the projections.
After narrowing they need `@testable import` (SwiftPM debug test builds
enable testability) or a small qualification SPI. Either is a qualification
change only, not host API.

## Limitations

- A baseline is a record, not an API-stability claim. Nothing in this
  slice is a release.
- The native baseline is copied from macOS CI output; it cannot be
  produced on Linux.

## CI evidence

- RED (intended, empty native baseline): run 48327195506 on `a85c5a9`.
  Ubuntu job 148385453321 passed: Core listing matched 976 symbols and
  DocC converted with warnings as errors. macOS job 148385451268 (Xcode
  27.2, hosted `xcode-27`) passed every earlier step and failed only the
  API check, printing the 499-line native listing as a unified diff.
- Linux DocC fix: the Ubuntu runner exposes `swift` through a
  `/usr/local/bin` symlink; DocC is now taken from the resolved toolchain
  directory (`/usr/share/swift/usr/bin/docc`).
- GREEN: run 48330279290 on `5dedca9`: Ubuntu job 148396558011 and macOS
  job 148396557217 passed; macOS printed "SwiftUIMD: 499 public symbols
  match" and DocC (`xcrun docc`, warnings as errors) succeeded.
- Narrowing: NR10.2 (`Docs/NR10-2-PACKAGE-ACCESS.md`) replaces both
  baselines with the host-only surface.
