# NR10.5 R0 — package-trait probe and engine start costs

Status: qualification evidence for decision D1 (packaging A) of
[NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md](NR10-5-SPECIAL-BLOCK-ENGINES-REVIEW.md).
No product code, manifest or pin changes.

## 1. What was probed

`Qualification/NR10-5-R0/Traits` mirrors the shape planned for R5:

| Package | Role |
|---|---|
| `Provider` (`TraitProbe`) | traits `Highlighting`, `AppleEngine`; both in `.default(enabledTraits:)` |
| — remote engine | Swift-Highlight `from: 1.1.0`, condition `.when(traits: ["Highlighting"])` |
| — local Apple-only engine | `AppleOnlyEngine` (imports Darwin), condition `.when(platforms: [.macOS, .iOS], traits: ["AppleEngine"])` |
| `ConsumerDefault` | depends on the provider without a `traits:` argument |
| `ConsumerNone` | `traits: []` |
| `ConsumerHighlight` | `traits: ["Highlighting"]` |

`TraitProbe.report` reports the traits compiled into the provider (`#if`)
and the engine modules linked (`#if canImport`). `run-trait-probe.sh`
also records whether the Swift-Highlight checkout was fetched at all.
`Scripts/verify-nr105-r0.py` compares the output exactly against the
expected result for each platform and build mode.

`Qualification/NR10-5-R0/EngineCosts` measures, for each engine:

- the time to create the provider;
- the time of the first, a different warm, and a repeated (cached) render;
- the growth in resident memory;
- the system-wide number of `com.apple.WebKit.WebContent` processes before and after.

## 2. Results — trait mechanics

Workflow `nr105-r0-probe.yml` ran on PR #50 at commit `c4fdb3d`:

- `linux` job: ubuntu-24.04, Swift 6.4.3.
- `apple` job: Xcode 27.2 with Swift 6.4.2, macOS 27.0.1.

All four modes passed the exact verifier.

| Mode | Default | `traits: []` | `["Highlighting"]` |
|---|---|---|---|
| SwiftPM, Linux | both traits; SwiftHighlight only (Apple engine excluded by platform) | nothing compiled, nothing linked | Highlighting / SwiftHighlight |
| SwiftPM, macOS | both traits; SwiftHighlight + AppleOnlyEngine | nothing | Highlighting / SwiftHighlight |
| xcodebuild, macOS | same as SwiftPM macOS | nothing | Highlighting / SwiftHighlight |
| xcodebuild, iOS Simulator (built modules) | SwiftHighlight + AppleOnlyEngine | none built | SwiftHighlight |
| Swift-Highlight fetched | yes (all modes) | **no** (all modes) | yes (all modes) |

Conclusions for packaging A:

1. Default traits apply automatically: a plain `.package(url:)` consumer
   gets every default engine without configuring anything. That is the
   "plain `MarkdownView`" behaviour D1 requires.
2. `traits: []` removes an engine completely. Its code is not compiled,
   it is not linked, and its remote dependency is not even resolved or
   fetched. A host that does not want Mermaid's WebKit producer therefore
   does not carry it in its graph.
3. Combining a platform condition with a trait condition works: the
   Apple-only engine is excluded off Apple platforms even though its trait
   is on by default. So `swift build` on Linux stays clean with the
   default traits.
4. `xcodebuild` honours the same trait selection for macOS and the iOS
   Simulator.

## 3. Results — engine start costs (macOS, Xcode 27.2, debug build)

| Engine | init | first render | warm render | cached | RSS growth | WebContent |
|---|---|---|---|---|---|---|
| Swift Math Engine | 0.1 ms | 1251 ms | 784 ms | 0.0 ms | 37.6 MB | 0 → 1 |
| KaTeX (rich adapter) | 5.8 ms | 1657 ms | 5.8 ms | 0.0 ms | 27.2 MB | 1 → 2 |
| Mermaid (rich adapter) | 0.1 ms | 548 ms | 69.5 ms | 0.0 ms | 0.9 MB | 1 → 2 |

Reading:

- Creating any provider is free (≤ 6 ms). The cost lies in the first
  render, which supports the lazy host: engines start on the first
  request, not when the provider is created.
- Each WebKit engine costs one more WebContent process. KaTeX's first
  render (1.7 s) includes loading WebKit into the process. Mermaid ran
  after KaTeX in the same process: WebKit was already loaded and its
  memory already counted, so its 0.5 s and 0.9 MB understate a cold
  Mermaid start.
- Swift Math Engine's warm render (784 ms, a different formula in inline
  mode) is close to its first render. This deserves a check in R4: it
  may be per-request font or table setup, or debug-build cost.
- The cached repeat costs nothing, because each provider caches the
  artifact by request.

### Limitations

- One run on a hosted runner, debug build, serialized in a single process.
  The order (math → KaTeX → Mermaid) affects the later rows. These are
  orders of magnitude, not gates or performance claims.
- The WebContent count is system-wide (`pgrep`), so it cannot be
  attributed to one engine. The math adapter does not use WebKit. Its
  0 → 1 is therefore not caused by it; it is likely a process left over
  from another run or started by the system.
- Not probed:
  - adding a package with traits through Xcode's package-dependency UI
    in an `.xcodeproj` app target (only `xcodebuild` on package schemes);
  - the runtime matrix (macOS 15 / iOS 18). Traits are resolved at build
    time, and the runtime lanes keep covering the product.

## 4. Decision consequence

The trait mechanics D1 relies on hold on Swift 6.4 and Xcode 27.2, on
Linux, macOS and the iOS Simulator. Packaging A stands; R1 (open content
kinds and explicit admission) can start. R5 will repeat these checks on
the real root manifest.
