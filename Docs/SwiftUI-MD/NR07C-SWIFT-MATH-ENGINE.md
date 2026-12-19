# NR07C — Swift Math Engine provider (NR10 wave 4)

Owner decision, 2026-12-09 (AGENTS.md, [NR10 audit](NR10-AUDIT-2026-12-09.md)):
NR07C is reopened. A new optional nested adapter, `Adapters/SwiftUIMDMath`,
may pin the exact Swift-Math-Engine revision
`2af331d4d36fa7c80f202a95d049267c105b20c6`. This is a temporary NR01
exception until a compatible engine release exists.

> **Superseded by [NR10.4](NR10-4-SWIFT-MATH-ENGINE-0-1.md):** the engine's
> 0.1.0 release ended the revision exception and the macOS 27 floor. The
> revision, floor and custody statements below are the historical NR07C record.

## Scope

- **New package.** `Adapters/SwiftUIMDMath` with the library product
  `SwiftUIMDMath`. Its type `SwiftMathEngineProvider` conforms to the existing
  `NativeRichArtifactProvider`.
  - It needs no change to the root package, Core, the semantic session or
    `NativeRichPDF`.
  - The root does not resolve or link the engine.
- **Math only.**
  - `mathInline` and `mathDisplay` go to the engine.
  - `mermaid` is refused explicitly with
    `SwiftMathEngineProviderError.unsupportedKind`. The semantic session then
    keeps the readable source fallback. Mermaid stays in `SwiftUIMDRich`.
- **Engine route.** `HeadlessEngine.render` with:
  - `HeadlessInput.math`
  - `HeadlessMode.inline` or `.display`
  - `HeadlessOutput.pdf(.openType)` with the packaged OpenType resources
  - `pointSize = request.mathPointSize` and zero padding
  - A transparent background, with black foreground for light appearance and
    white for dark (the same contract as the KaTeX provider)
- **No recognition in the engine.** The engine receives only the typed formula
  literal that SwiftGFM recognized. There is no second math grammar and no
  dollar inference.
- **Geometry.** The engine viewport becomes the `NativeRichPDF` envelope:
  width, height and baseline measured from the top, the same convention as
  `FormulaViewport`. The NR06 inline reservation follows from it. No math axis
  or ink bounds are fabricated.
- **Threading.** The engine is synchronous and owns its native resources on
  the calling thread. The provider runs each render in one detached task and
  forwards cancellation. The main actor is never blocked.
- **Cache.** The cache is an instance-local LRU keyed on the exact
  `RichArtifactRequest`, with the same bounds as the rich adapter (16 entries,
  16 MiB). Failed or cancelled results are never retained.
- **Platforms.**
  - The engine declares macOS 27.0 only, so the adapter does too. The root
    floors (macOS 15 / iOS 18) are unchanged.
  - KaTeX stays the transitional math path until the engine lowers and
    qualifies its floors.

## Qualification (macOS 27 native gate)

**Custody** (`Scripts/verify-nr07c-math.py custody`):
- The runner runs macOS 27 or later.
- The engine pin is exactly the approved revision, and the checkout HEAD
  matches and is clean.
- Swift-GFM is identical to the root receipt.
- The receipt is retained.

**Tests** (5, exact inventory), all against the real engine:
1. `nr07cInlineMathUsesEngineArtworkAndMetrics`: geometry, NR06 metrics, ink,
   and point-size scaling.
2. `nr07cDisplayModeAndAppearanceReachTheEngine`: display mode is taller than
   inline and has no inline metrics; dark gives light ink.
3. `nr07cRefusesMermaidAndInvalidFormulasExplicitly`: explicit refusals, with
   nothing retained.
4. `nr07cCachesExactRequestsOnly`: appearance and size are part of the key.
5. `nr07cSemanticSessionBindsEngineMath`: one inline attachment and one
   display block through the production semantic session. Retains
   `nr07c-engine-math.png`.

The CI adds two macOS steps: resolve plus custody, then tests plus inventory
and evidence. No existing step or gate changes.

## RED

The provider is a stub that throws `notImplemented`. Expected: all five tests
fail by name on macOS. Custody must already pass.

## Limitations

- The provider does not take the foreground colour from the semantic style.
  The `RichArtifactRequest` carries only the appearance; using the style's ink
  colour would need a separate request-contract change.
- Only `HeadlessInput.math` with the established OpenType selection is used.
  The 20 versioned routes and the structural selection are not admitted.
- A visual comparison with KaTeX output is not part of this wave (NR09D).

### RED correction

`3cb6cf6` imported `SwiftMathNative`, which is the engine's product name. The
module behind that product is `RhoeMathHeadless`. `3cb6cf6` therefore cannot
compile and is not the observed RED. The stub now imports `RhoeMathHeadless`;
the tests are unchanged.

### Observed RED (`726a245`, macOS 27.0.1, Xcode 27.2)

- **Custody passed.** The adapter's resolved closure:

  | Package | Resolved as |
  |---|---|
  | `swift-math-engine` | revision `2af331d…` exactly |
  | `swift-gfm` | 1.2.0, identical to the root |
  | `swift-crypto` | 5.2.0 (exact pin of the engine) |
  | `swift-asn1` | 1.7.6 (dependency of `swift-crypto`) |

- **All five witnesses failed by name** with 7 issues: `.notImplemented`, the
  wrong refusal for Mermaid, and no inline attachment or producer call
  through the session.
- **Every other group stayed green:** root, highlight, witness, rich, NR08D and Linux.
- **Weak assertion.** `blockIDs.count == 1` did not fail in RED, because a
  refused display formula still occupies a semantic block. GREEN therefore
  relies on the inline attachment and the producer count, not on that
  assertion.

## GREEN

The provider renders through `HeadlessEngine` as specified in Scope:
- one detached task per render, with cancellation forwarded;
- an exact-request LRU cache;
- a refusal that names the engine's `HeadlessFailure` stage and message;
- `missingGeometry` when the engine returns no viewport.

### Observed GREEN run (`f62c831`) and custody receipt correction

The five witnesses passed on macOS 27.0.1:
- `5 exact math methods started and passed`
- the evidence PNG was retained;
- custody passed again with the same closure as in RED.

The job then failed in the existing step `Reverify root producer custody`
with `Cross-scope producer mismatch: swift-gfm`. The cause was the new
receipt `math.json`:
- it used the shape `{state, location}`;
- `verify-nr09b-producer.py` compares every retained receipt, which use the
  shape `{version, revision, location}`, so the two never matched.

The math receipt now uses the producer shape. The custody step itself
requires the math adapter's Swift-GFM entry to equal the root receipt
exactly. No existing check was changed.

## Observed CI evidence

`2d877a9` passed on macOS 27.0.1 (Xcode 27.2, `core (xcode-27)`) and on
Linux (`core (ubuntu-24.04)`).
- **Math adapter:** `5 exact math methods started and passed`. The evidence
  `nr07c-engine-math.png` was retained.
- **Engine custody:** exact revision `2af331d…`, checkout clean. The adapter
  resolved the same Swift-GFM 1.2.0 receipt as the root.
- **Unchanged groups:** native root 75, portable 112, highlight 6 + 1, NR09A
  witness 17, rich adapter 7, NR08D 2, plus every evidence gate and the root
  custody reverification.
