# NR10.4: Swift Math Engine 0.1.x for the math adapter

Owner decision 2026-12-09: after NR10.3, move the math adapter to the
released engine as its own slice, then retire KaTeX as a separate slice.

Swift-Math-Engine published its first tagged release, **0.1.0** (annotated
tag `e6a40a5`, commit `32c179ba2bb1bc170a362066a35a6a4596feb94c`). It declares
macOS 15 and iOS 18, builds `SwiftMathStructural` on Linux, and renames its
modules from `RhoeMath*` to `SwiftMath*`. Its CHANGELOG calls it an early
development release; before 1.0.0 any minor release may change the public API.

That ends the two NR07C/NR10 temporaries for `Adapters/SwiftUIMDMath`: the
exact-revision exception to the NR01 release-range policy, and the macOS 27
floor.

## Change

| | Before (NR07C) | After |
| --- | --- | --- |
| Requirement | `revision: "2af331d…"` | `.upToNextMinor(from: "0.1.0")` (pre-1.0: minor-compatible) |
| Adapter floors | `.macOS("27.0")` | `.macOS(.v15), .iOS(.v18)`, the root floors |
| Module | `RhoeMathHeadless` | `SwiftMathNative` |
| Request | `HeadlessRequest(source:…, input: .math, …)` (no longer public) | `HeadlessRequest(tex:…)`, the engine's single public source profile |
| Provider identity | `swift-math-engine-2af331d…/math-opentype-pdf-1` | `swift-math-engine-0.1/tex-opentype-pdf-1` |
| Custody | exact revision, macOS 27 runner | stable `0.1.x` release; public tag, lock and clean checkout agree; Apple runner |

The provider identity names the admitted minor line and the request shape
(TeX source, OpenType PDF). It changes with any change of minor line or
request shape; the exact resolved release and revision are retained by the
custody receipt (`math.json`, `math.Package.resolved`).

The public source profile first runs the standard math grammar and falls
back to the engine's macro/text grammar when that rejects the source. The
adapter previously selected the math grammar only. The existing adapter test
that an incomplete formula (`\frac{`) is refused explicitly guards this
difference.

The engine also requires `swift-crypto` from 5.2.0, linked only on Linux, so
the adapter resolves `swift-crypto` and `swift-asn1`. They are not linked into
the Apple build.

## RED

Commit `b5970b1` tightened `Scripts/verify-nr07c-math.py custody` to admit only a
released 0.1.x engine. It also added the math adapter to the NR10.3 macOS 15
runtime lane. Against the revision pin, both lanes failed with `Engine is not a
released version`:

- `core (xcode-27)` failed in run 48411908482.
- `runtime (macOS 15)` failed in run 48411908582. The 220 root tests still passed
  in that run.

## GREEN

The manifest, import, request and identity changes above. See the PR's final
head for CI evidence. The required gates are:

- custody of 0.1.x with tag, lock and checkout agreeing;
- the five exact adapter tests and the engine evidence PNG in `core (xcode-27)`;
- the same tests on actual macOS 15.8.2 in the runtime matrix.

## Limitations

- The adapter tests are macOS-only (AppKit rasterization), so there is no iOS
  runtime run of the adapter yet, although the adapter now declares iOS 18.
- Release qualification of the engine itself (its own CI, outside client at
  the floors) belongs to the engine repository; this slice qualifies only
  the adapter's use of it.
- KaTeX is unchanged; its retirement is the next slice.
