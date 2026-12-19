# NR10.3: minimum-OS runtime matrix

Owner decisions 2026-12-09: "NR10.3 zuerst"; for iOS 18, "Option 1, sonst
Option 2" (build the tests with Swift 6.4.3 against the iOS 18 SDK testing
stack; fall back to a smoke-test app). Option 1 succeeded; Option 2 was not
needed.

The declared floors are macOS 15 and iOS 18 (see `Docs/PLATFORM-POLICY.md`).
Until now CI built for those floors but never ran on them. The workflow
`.github/workflows/runtime-matrix.yml` now runs the root test suites on
actual macOS 15 and on an actual iOS 18.6 simulator runtime, for every pull
request.

## Why no standard Xcode setup works

| Hosted image | Xcode / Swift | Minimum-OS runtime | Problem |
| --- | --- | --- | --- |
| `macos-15` | Xcode 26.3 / Swift 6.2.4 | macOS 15.8, iOS 18.5 and 18.6 simulators | rejects the tools-6.4 manifests |
| `xcode-27` | Xcode 27.2 / Swift 6.4.2 | macOS 27, iOS 27 simulators only | "iOS 18.6 is not available for download" |

Two cross-combinations failed and are not used:

- Test bundles built with Xcode 27.2 for iOS 18.0, run on iOS 18.6 with
  Xcode 26.3, do not load: `Symbol not found: Testing.SourceLocation.__uncheckedFileID…`
  (Xcode 27's Swift Testing ABI is newer than the one on the iOS 18 image).
- The same bundles with Xcode 27's Testing frameworks put first on the DYLD
  paths crash `xctest` with SIGSEGV while bootstrapping, before any test.

## What runs

Both jobs run on `macos-15` with the official swift.org 6.4.3 toolchain
(`swift-6.4.3-RELEASE-osx.pkg`; signature checked with `pkgutil
--check-signature`, "Developer ID Installer: Swift Open Source") and
`DEVELOPER_DIR` = Xcode 26.3 for the SDKs.

- **`runtime (macOS 15)`**: `swift test --xunit-output`; the binaries target
  `arm64-apple-macosx15.0` and run on the macOS 15 host.
- **`runtime (iOS 18 Simulator)`**: `swift build --build-tests --triple
  arm64-apple-ios18.0-simulator` against the Xcode 26.3 iOS Simulator SDK and
  that platform's Swift Testing and XCTest. SwiftPM produces one bundle per
  test module. `xctest` does not run SwiftPM-built Swift Testing bundles, so
  `Qualification/NR10-3/IOSTestRunner.swift` (built for the same target) runs
  in a booted iPhone 16 Pro simulator on the iOS 18.6 runtime. It `dlopen`s
  every bundle and calls Swift Testing's ABI v0 entry point
  (`swt_abiv0_getEntryPoint`), writing each JSON record as one line.

Product code is compiled for the floor deployment targets (macOS 15.0, iOS
18.0) and runs unmodified on the minimum OS runtime. Only the test harness
differs between the two lanes.

## Verification from structured results

Console output of parallel tests loses bytes on hosted runners ("Process
count mismatch" in the console-based verifier). The runtime jobs therefore
use `Scripts/verify-test-results.py`, which reads structured results:

- `xunit`: the `*-swift-testing.xml` written by `swift test --xunit-output`;
- `abi`: the ABI v0 JSON records written by the iOS runner.

Every `@Test func` in `Tests/SwiftUIMDCoreTests` and `Tests/SwiftUIMDTests`
must appear exactly once for its module and pass. No other test, failure,
issue outside a test, skip or duplicate is admitted. With `--ios`, regions
inside `#if os(macOS)` are not compiled for iOS, so their tests are not
expected; any other compile condition is refused rather than guessed.

## Evidence

| Lane | Run | Commit | Result |
| --- | --- | --- | --- |
| macOS 15 | [48367051296](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/48367051296) | `68de857` | macOS 15.8.2 (24H232), Swift 6.4.3, target `arm64-apple-macosx15.0`: 121 Core + 99 native = **220 exact tests passed** |
| iOS 18 | [48396916558](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/48396916558) | `a7cf2fb` | iOS 18.6 simulator runtime, iPhone 16 Pro, Swift 6.4.3, iOS Simulator 26.2 SDK, target `arm64-apple-ios18.0-simulator`: 121 Core + 18 native = **139 exact tests passed** |

The final head of the pull request runs both lanes again; artifacts
`runtime-macos-15` and `runtime-ios-18` retain the OS, compiler, device,
build log, result file and records.

## Supporting changes

- `Tests/SwiftUIMDTests/NativeSemanticTableCompositionTests.swift`: the pixel
  helpers use CoreGraphics/ImageIO instead of AppKit, so the native test target
  compiles for iOS; AppKit-only tests stay behind `#if os(macOS)`.
- `Sources/SwiftUIMDSpecimen/SpecimenApp.swift`: on platforms other than
  macOS the specimen executable gets a one-line entry point, so the package
  links for iOS. The macOS specimen window is unchanged.

## Limitations

- On iOS only 18 of the 99 native tests run; the other 81 are inside
  `#if os(macOS)` (AppKit rendering, pixel and PDF checks). iOS native
  rendering is therefore covered by the shared preparation, projection and
  accessibility tests, not by iOS pixel comparison.
- The iOS lane is a simulator on Apple silicon, not an iPhone or iPad device.
  iPadOS is not run separately.
- The optional adapters (Rich, Highlight, Math) and the qualification
  packages are not in the runtime matrix; they keep their existing gates.
  Rich rendering and attachment layout on the minimum OS remain open, as
  `Docs/PLATFORM-POLICY.md` says.
- The toolchain is swift.org 6.4.3 with the Xcode 26.3 SDKs, not an Xcode
  release with Swift 6.4. The Xcode 27 build for the iOS Simulator SDK stays
  in the regular `core (xcode-27)` lane.
- The swift.org toolchain download (about 1.6 GB) is not cached.
