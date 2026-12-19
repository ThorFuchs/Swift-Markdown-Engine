# NR09B.6c.2a — recursive semantic block composition (RED contract)

**Status:** test-first candidate, deliberately nil preparation scaffold, not an accepted implementation. Exact intake: PR #31 GREEN candidate `f180f62c45ff97a58519800b68a9e245a1b7bdad`, tree `0a9a022029ff7ebc5e70c91dbbc90b4f1e3d060e`. Its full native/Linux/iOS-SDK qualification and protected integration remain prerequisites; do not merge this slice against an unaccepted predecessor. Rebase by ancestry-preserving integration of the actual qualified main and requalify before admission. Swift 6.4, macOS 15/iOS 18, existing pins unchanged.

## Why this slice

The actual `SemanticBlockSequenceIndex` retains direct root, quote and list-item sequences and breadcrumb identities. `SemanticRoleContextIndex` owns the original body-root role paths. `SemanticCompoundGeometry` already resolves list item/marker/spacing requests and quote rail/surface/padding. Existing NativeListView/NativeQuoteView render a separate legacy style path; the native semantic marker, table and paragraph components are individually available. Do not copy their layout rules into another parser or flatten nested descendants.

The missing seam is an immutable composition plan consuming the existing direct sequence and original style context. Build it once for a selected semantic style, outside view bodies. Both the full reader and a focused reader query the same revision-scoped plan; focus is a read-only lens, not a new document, parse, role root or editor anchor.

## Contract

- Build the authoritative sequence index and context from the same prepared display document. Preserve exact root and direct child order and identity. List blocks contain item-owned sequence references in actual item order; quotes contain their one child sequence reference. All other blocks remain exact prepared leaf projections, including code, rich math, table, diagnostics and deferred footnote. No invented synthetic blocks, source IDs, markers or resource requests. Do not descend into endnote bodies in this slice: the structural index has them, but role context presently admits their visible placeholders only. Focus into them refuses explicitly until the native endnote/context gate.
- Resolve compound geometry against the original full role path and exact selection. Preserve v1 versus v2 task marker policy, ordinals, checked state, marker position, tightness, explicit zero, item gap and nested after-spacing. The plan retains requests rather than promising actual native placement. A block renderer owns local before/after; the sequence adds no second gap or implicit margin collapse. Tight-list trimming and actual native inside/outside marker geometry need separate reviewed witnesses.
- Require every admitted sequence/entry to be reachable from root exactly once, with matching parent/container and breadcrumb chain. Reject any inconsistent/foreign or unsupported focus; no silent partial plan. All leaves retain their exact prepared projection, including typed inline rich occurrence identities. Reuse the same context and selected style for focused content.
- Bound work/depth by the admitted document and sequence index; no unbounded recursion, mutable source, editor transactions, page state, parsing or I/O.

## Named RED acceptance

Add exactly three portable methods, preserving all prior methods and production renderer behavior:

1. `nr09bCompoundCompositionConservesDirectHierarchyAndFocusedContext`: traverse genuine mixed nested quote/list source and compare each direct sequence, breadcrumb, original block ID, role path and geometry to existing authorities. Verify inherited list-item font in a focused nested paragraph.
2. `nr09bCompoundCompositionPreservesProfileMarkersTightnessAndLocalGeometry`: actual ordered tasks in both profiles, explicit zero/defaults, nested after-spacing and loose list policy.
3. `nr09bCompoundCompositionRejectsForeignFocusAndRetainsAtomicFallbacks`: table and deferred endnote remain leaves, foreign focus and unadmitted endnote focus refuse.

Expected RED on exact source: 106 portable starts, 103 old passes, exactly three new failures at nil preparation; if macOS runs, 75 previously admitted native starts/passes are expected on the preceding table-image GREEN basis (not yet independently observed at intake). Compiler, runner, missing/duplicate event, or unrelated failure is HOLD. No test expectation may be weakened to manufacture GREEN. The existing exact inventory checker remains unchanged on RED; raise portable inventory only for GREEN.

## Subsequent bounded implementation

- .2a GREEN: build the real portable plan using the established index/geometry and validate its exact identities and focus. Qualify 106 portable and predecessor native regression; no native rendering claims.
- .2b Native compound placement: consume these plans with existing NativeSemanticMarkerRenderer, NativeSemanticSurfaceRenderer and prepared semantic paragraph/heading leaves. Prepare all work outside body; exact item gaps, quote rail/surface once, local before/after applied once; pixel/geometry tests for nested compounds, outside markers and v1/v2 tasks. Treat actual CSS-like inside inline marker placement as its own measured gate; no pretending an HStack is inline flow. Preserve native rich fallback; no missing/dropped leaf.
- .2c Focused sequence: same prepared compound/leaf values and ancestor context, revision/selection and resource identity; prove full versus focused native presentation, no duplicate parse/provider requests. Endnote bodies, raw HTML source paint and remaining leaf dispatch continue in .6c.3; whole semantic rich-provider rebind in .7. No editor or pagination.

No runtime behavior change in this RED candidate other than the new uncalled nil scaffold. No API freeze, release, or changed dependency/platform policy.

## Observed RED and GREEN candidate

The corrected exact RED `4dec6b63b4f762982f557da70c903d1bb1816f88` compiled and executed on both platforms in [run 46927346634](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46927346634): 106 portable starts, 103 passes, exactly three named failures at the nil scaffold, one issue each, on Linux and macOS. All 75 native regression methods passed on macOS. No missing or duplicate events in the observed logs. The original compile HOLD remains in history. Main `da61021301d375905ed6ea956ee296cc5ae48207` independently passed full [post-merge qualification](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46924876443).

GREEN builds an immutable plan from the existing sequence and role indexes, traversing admitted sequences by a bounded worklist, checking original child identities, parent/container linkage, uniqueness and original role paths, retaining exact leaves and semantic geometry. No endnote-body focus or native placement claim. Raise the portable inventory to 106; all existing assertions, native tests, pins and workflow gates remain. GREEN execution pending.
