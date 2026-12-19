# NR09B.5 — geometry and reading adjustments

## Intake: B.4b accepted

Exact accepted GREEN 60a2f19e8dc47a54aabb95a87aad7fa42e67e90b, tree
588bf2e389611a54f58cf3bf9e50386f214a14e4. Owner Apple archive SHA-256
d87ea795b4b1c6d2ee1252b0f3d8d4b6e651ecbf7c94735fba4c8024aaf26da5.
65/65 manifest payloads; 75 portable + 57 native + 11 donor methods
passed, all 16 qualification steps exit zero, 30 PNGs decoded and
nine new paint originals independently inspected. Both modes 664x72
wide / 214x168 narrow; solid, horizontal/reverse and noncardinal
gradient sampling PASS; prior six named font families conserved.
Linux job 141529017922: 75 root + 4 highlight + 11 donor = 90 PASS;
hosted Apple remains toolchain HOLD. Apple RED2 archive remains
owner-reported/unverified, not retroactively accepted. GREEN has its
own independently accepted evidence. See PR #15 acceptance comment
7264494360. Scope remains opt-in typography/paint, not full document
integration, iOS, or cross-renderer parity. NR09B-C01 remains open.

## B.5a RED: logical reading geometry

Start with three typed logical channels: reading width/leading/paragraph
spacing, effective contextual leading, and local block before/after
requests. No native frame, point conversion, line measurement or
layout changes yet. Reuse the admitted canonical snapshot and window
adjustments; no theme/token resolver or parsing.

- The root reference is the existing canonical 16 logical pixels.
  Convert rem layout lengths once at this fixed reference, never scale
  them by textPercent. Preserve zero overrides. Reading default measure
  comes from the selected mode's reading layout. Window narrow/standard/
  wide retain 52/68/84 zero-glyph-advance units, not fixed pixel widths
  or guaranteed characters per line. Native font measurement is B.5b.
- Reading leading uses selected mode layout or explicit window override.
  Effective text leading is a unitless ratio, NOT SwiftUI lineSpacing.
  Ordered ancestor traversal, body as root, no paper or repeated body.
  Heading default 1.2 (pinned MarkdownStyleBaseline), explicit heading
  leading takes precedence. Window override applies to body, paragraph,
  quote, ordinary/task list item, not heading-specific leading. A direct
  paragraph of quote/list/task adopts its parent's already resolved
  leading only when that parent has an explicit leading declaration or
  applicable window override. Deeper descendants may set their own.
  V1 structural task uses listItem base; v2 uses same-element explicit
  task overlay on listItem. This is a proposed native layout policy
  extending the existing text overlay; CSS differences remain explicit
  under NR09B-C01. Do not infer computed WebKit parity. Record owner
  (role, heading baseline, or window adjustment).
- Role-local block spacing only for admitted headings, paragraph, quote,
  code, list containers and v2 table/thematic break. Canonical baseline:
  h1 0/24, h2 32/9.6, h3..6 24/12; paragraph/quote 0/paragraphSpacing;
  pre 0/paragraphSpacing; list 0/paragraphSpacing; table
  0/paragraphSpacing. Explicit permitted before/after win; v2 thematic
  break already requires explicit before/after. Inactive/reserved and
  nonapplicable roles return nil, not fabricated zero geometry. These
  are local requests, not collapsed margins, first/last item trimming,
  or sibling placements. List itemSpacing/markerPosition/indent,
  paragraph first-line indent/alignment, table measure/cell geometry,
  code overflow and nested placement require subsequent focused gates.

Four new portable methods deliberately fail against nil-returning
scaffolds; expect 75 existing passes and four new assertion failures
on Linux, no compiler errors. Previous inventory checker retained
until GREEN. GREEN must include pinned donor emission witnesses for
the adjustment/spacing rules and independently reconcile exact method
inventory. Preserve font/paint and all existing tests and pins.

## Later B.5 and B.6 gates

After B.5a portable GREEN, qualify native width using measured actual
zero-glyph advance for the selected font; native line-height/leading
policy needs measured baseline distances and diagnostics for limitations,
not a direct multiplication of SwiftUI lineSpacing by a CSS ratio.
Keep source/occurrence identity, exact selection, text bytes, inert
links and prepared attachment geometry. Alignment and indentation,
remaining local layout and full compound placement will be implemented
in subsequent scoped RED/GREEN steps. No automatic app integration,
dependency repin, donor change, merge, or release.


## B.5a RED1 compile HOLD / RED2 repair

Exact RED1 3ef6b359d81a314c8d0991545e8948d2f998c2f1, tree
d164a5083c7fb06900b469145197ad26348118ee, direct accepted B.4b GREEN parent.
Linux job 141537764661, Swift 6.4.3: toolchain and dependency resolution
passed; test compilation failed before any method started.
SemanticGeometryProjectionTests.swift:46:83: argument 'before' must
precede argument 'measure'. Hosted Apple job 141537764444 held at
Swift 6.1.2 toolchain preflight. No compiled RED or regression inference.

RED2 changes only the named-argument order in the table fixture to
match the canonical ResolvedRoleLayout initializer. Both values,
all four method identities, every assertion and production scaffold
remain identical. No prior tests, inventory checker, dependencies,
donor sources or native renderer changed. Require exact RED2 Linux
execution: 79 starts, 75 prior passes, precisely four expected
scaffold assertion failures, no unaccounted methods. A compiler
failure is HOLD, not RED. GREEN still gated on observed RED.


## B.5a RED2 observed / GREEN candidate

Exact RED2 ffd48e1dd307585fee7cd5f9d86f9927b0f0ee70, tree
5cceb5a93c6627d25a44d063097c6ce108aa4ef6. Linux job 141540449902:
Swift 6.4.3, build 29.07s, 79 unique starts, 75 previous passes,
exactly four new scaffold assertion failures, no missing or duplicate
starts, 0.959s. Hosted Apple job 141540450151 preflight HOLD.
Portable RED independently accepted. Downstream highlight/donor skipped.

GREEN implements the three typed channels without native layout changes.
Fixed px/rem lengths use the canonical 16px root reference, independent
of textPercent. Width adjustments preserve zero-glyph units. Effective
leading tracks applicable local declarations and the already resolved
direct parent; no descendant paragraph inherits a distant override as
a direct parent rule. Task leading extends the agreed same-element
native overlay; explicit task > list base, absent v1 task cannot grant
new properties. Heading default 1.2 and local spacing defaults mirror
the pinned donor baseline and final pre/list/table rules. Explicit zero
survives. No actual line height, glyph metric, margin collapse,
indentation, alignment, table placement or document integration claim.

All four RED methods and all earlier root/native methods unchanged.
Two actual pinned donor declaration witnesses cover both modes/profiles,
85/100/135 text zoom, all four width/leading choices, local spacing
and zero overrides, absent direct-parent leading, explicit active task
leading and heading-local defaults. These are declaration and logical
value witnesses, not measured CSS or Apple geometry. Exact inventory
79 portable, 57 Apple-only, 13 donor; GREEN execution pending.
NR09B-C01, the unreviewed prior Apple RED2 archive, and full compound/
document/iOS/renderer qualification remain open. No dependency,
canonical donor source, native renderer, merge, release or app changes.


## B.5a portable GREEN acceptance / B.5b.1 RED candidate

Exact GREEN f39cd861bc95b31848a556f6bc7172454007f3b1, tree
b3c87abf6b43780ec42a9d00724fbef0bda41b05. Linux job 141551074201:
Swift 6.4.3, build 36.33s, 79 exact root methods passed including
all four former RED methods; 4 highlight and 13 exact donor methods
passed including both new geometry witnesses. 96 total executions;
generator/pins PASS. Hosted Apple job 141551074535 remains Swift
6.1.2 HOLD. B.5a portable accepted; Apple regression for that
commit is still to be observed in the next native return.

Divide B.5b into two independently qualified slices. B.5b.1 first
measures the reading column; B.5b.2 implements measured baseline
spacing and local vertical geometry after width is stable.
Alignment/indentation, mixed-line/attachment policy and compound
placement remain explicitly gated; not complete B.5 acceptance.

### B.5b.1 contract

- Prepare from the exact admitted selection using the existing logical
  reading geometry, body typography and qualified native font resolver.
  No second font resolver, font download, or theme lookup. The receipt
  retains selection, logical request, body font and metric authority.
  Fixed logical px/rem widths map to points 1:1 by the existing native
  logical point policy; do not apply text zoom to fixed widths or
  paragraph spacing. No physical DPI equivalence claim.
- For 52/68/84 units use the width of zero in the already once-scaled
  body font, not a constant estimated character width. When the resolver
  has a verified PostScript face, measure the actual Core Text zero
  glyph advance of that face at the resolved size, recheck its name
  and glyph validity. Label this coreTextNamedFace, not proof of all
  rendered SwiftUI glyph runs.
- Generic/system SwiftUI Font is opaque, including a named-family
  fallback with no verified PostScript face. Measure the intrinsic
  size of a fixed-size Text("0") with that exact resolved Font request
  through the platform's native hosting measurement, outside view body,
  once per preparation. On macOS NSHostingView.fittingSize; on iOS
  UIHostingController.sizeThatFits(in:). Explicit source
  swiftUIIntrinsicZero: intrinsic text width can include layout rounding;
  it is not a verified physical advance or guaranteed CSS ch parity.
  No arbitrary font lookup or fabricated fallback advance. Nonpositive,
  nonfinite or otherwise invalid metrics refuse preparation. Named face
  failure refuses rather than inventing a generic metric. iOS build/runtime
  remains unqualified until its own gate.
- Requested width = measured zero width times unit count. Constrain
  it to a host-supplied finite positive available width; nil means
  unconstrained. Zero/negative/NaN/infinite available width refuses
  the explicit column initializer, not silently replaced by a default.
  The opt-in SwiftUI frame offers that width to existing content; no
  clipping, wrapping overrides for code/table, reading viewport discovery
  or document/attachment rebinding. Noncompliant child overflow is not
  solved by a frame and remains a compound-placement gate.
- Unitless leading and paragraph spacing remain in the receipt but
  are not applied by this slice. No claim of measured baseline
  distance, first-line indent, alignment, sibling spacing or layout
  parity. Keep paint and typography preparation identical.

Four new Apple-only RED methods specify fixed measure and invalid width
guards, exact named Menlo zero advance at three zoom levels and three
width settings, generic intrinsic width for all three designs with an
independent SwiftUI ImageRenderer zero probe (one-point rounding
tolerance), and visible painted paragraph reflow at 640/214 points
with source and inert-link conservation. Named receipt requires an
actual installed Menlo face; absence is HOLD for that witness. Native
PNG evidence and measured receipts will be retained in GREEN.
The API boundaries deliberately return nil; frame not implemented.
No existing test method, production renderer, pin or donor source
changed. Linux remains 79 root + 4 highlight + 13 donor (96 expected).
Apple RED expects 79 portable + 57 existing native + 13 donor
passes, four new expected native assertion failures (153 total starts).
Compile/toolchain failure is HOLD. The exact RED script reuses previous
font and paint receipt checks, verifies all names, pins and helper
paths, and writes a checksummed return. Successful RED qualification
exit zero means expected RED, not a passing new feature.
No merge, release, repin, app integration, or renderer-parity claims.
NR09B-C01 and historical unreviewed B.4b RED2 archive remain open.


## B.5b.1 RED accepted / GREEN candidate

Exact RED 1e4deb8d5d7a1837c5a2dfeea520c963995caf86, tree
5cce017ca5b3beec6a7678096f3fe1d3ab038b36, direct B.5a GREEN parent.
Owner Apple RED archive SHA-256
b56f0530e7d45f9c87b413e2f6cd7a3b720888477356b2426c9da53d6007507f:
independently recomputed, matches sidecar, 65/65 manifest payloads
match, no unlisted or nonregular files. macOS 27.3 (26C5035r), Swift
6.4.2, Xcode 27.2 (27B48), arm64. Root build 35.14s. Exact root
140 unique starts, 79 portable and 57 native passes, exactly four
new native scaffold failures; 13 exact donor starts/passes. 149
previous passes, four expected RED, no unaccounted starts. Root exit
1 expected; exact RED verifier and other qualification steps PASS,
overall exit 0. All 30 existing PNGs independently decoded; previous
six named families, typography wrap, nine paint PNG receipts passed.
Source tracked clean, two generated untracked locks only.
Linux job 141555895233: 79 exact root + 4 highlight + 13 exact donor
= 96 PASS, pins/generator passed. Hosted Apple 141555894919 remains
Swift 6.1.2 toolchain HOLD. Native RED independently accepted.

GREEN implements the scoped native reading preparation and constrained
column: use the logical reading projection, once-scaled body typography
and existing native font resolver. Fixed width stays in logical points,
no glyph probe needed. Symbolic width uses Core Text U+0030 advance of
the verified PostScript face (family/name/glyph/finite advance checked),
or actual SwiftUI intrinsic zero Text probe using NSHostingView on macOS
and UIHostingController on iOS for opaque generic/fallback fonts. Keep
the metric-source distinction; no invented fallback face or zero width,
no additional font scaling. The host's positive finite width caps the
request, nil is unconstrained. Frame offers the width to existing
content without clipping, resource activation or automatic rebinding.
No measurement in body; no changes to typography, paint, portable
geometry, donor, dependency pins or any of the 153 test methods.

GREEN inventories: 79 portable, 61 native, 13 donor. Preserve existing
font/paint receipts; require nine named and six generic metric receipts,
independent generic rendered-zero comparison, one actual reflow receipt
and two new PNGs at 640/214 points. The exact new script runs all tests,
pins and previous evidence checks. Native compilation/execution and
visual review still pending. iOS implementation path is unqualified;
no platform-floor change. The leading ratio and paragraph spacing are
retained but not applied by this slice; B.5b.2 requires actual baseline
measurements, vertical placement and declared limits. No merge, release
or app integration. NR09B-C01 and historical missing B.4b RED2 archive
remain open; no CSS/Typst parity claims.


## B.5b.1 GREEN accepted / B.5b.2 RED candidate

Exact accepted GREEN bc3b156d0556191c8945b313d18ab7f6e4b17750,
tree 2ec899adcb9f1721a54a27a384b1494457916338.
Owner archive SHA-256 e468fa17455e248c094fa7fde05587006c39624b794ad83346eaaf8fb62da601
independently recomputed, matches sidecar; 68/68 internal payload
hashes, no unlisted/duplicate/unsafe files. arm64 macOS 27.3,
Swift 6.4.2/Xcode 27.2. Build 22.25s; 79 portable + 61 native +
13 donor exact passes, 17 qualification steps and overall exit zero.
All 32 PNGs decoded. New reading originals 640x72 (3 lines) and
214x216 (9 lines), independently counted 6717/6698 dark ink pixels,
visible strong/emphasis/inert-link paint conserved. Nine Menlo
advance receipts at 17/20/27pt: 10.23486328125 / 12.041015625 /
16.25537109375 points, exact products with 52/68/84. Six generic
intrinsic-zero probes within 0.5pt of independent rendered widths.
Earlier native font/paint receipts PASS. Tracked source clean,
two generated untracked locks only. Linux 141560122263:
79 exact root + 4 highlight + 13 exact donor = 96 PASS.
Hosted Apple 141560121982 remains Swift 6.1.2 HOLD.
Acceptance comment 7265702174. Scoped reading width only.

### B.5b.2 — native leading and local vertical geometry (RED)

The first vertical projection is opt-in for an actual prepared paragraph
or heading (including a nested paragraph when the host supplies its
indexed context). Not a general block or document renderer.
Use exact block occurrence, role path, selection, existing paint
preparation and the qualified contextual reference font resolver.
Check block role/level, path and revision before work; preserve
ordinary paint, source bytes, attachment admission and inert links.
Unsupported block types and foreign contexts refuse.

- Keep the logical leading ratio and provenance from B.5a. Requested
  baseline interval = that ratio * the once-scaled contextual block
  reference font size (logical points). This is a request, not a
  measured distance. Never multiply lineSpacing directly by the ratio.
- For homogeneous resolved fonts only, measure the natural spacing
  outside body with two native intrinsic Text probes in the exact
  reference Font, one "H0H" row and three identical rows separated
  by newline, lineSpacing(0), fixedSize. Use difference of heights
  divided by two; this estimates the natural interval for homogeneous
  lines, not individual baseline origins or a physical font-height
  claim. Use platform hosting measurement as in B.5b.1.
  Reject nonfinite/nonpositive probes; no guessed font metric.
  Additional lineSpacing = max(0, requested - natural).
  If requested < natural, retain native minimum and report
  nativeMinimumRetained; never compress or clip glyphs.
- If run fonts differ from the reference (including size/weight/slant
  or fallback resolution), legacy fallback text is present, or
  explicit attachments are bound, preserve the original paint and
  attachment layout with no extra lineSpacing. Keep the requested
  interval and disclose mixed/legacy/attachment deferral. Do not
  claim a calibrated baseline in these cases; nil metric/extra
  is not zero. Later mixed-line and compound gates own this policy.
- Apply local B.5a before/after requests once as top/bottom padding
  using 1 logical pixel -> 1 point, never text zoom. Keep explicit
  zero. No CSS margin collapse, sibling placement, first/last
  list trimming, container padding or native width policy changes.
  Retain heading accessibility through the existing native HeadingView.
  No implicit rebind, resource activation or measurement in body.
- Actual native pixel evidence: render three identical H0H rows
  at 2x through qualified paint, explicit leading and block view.
  Independently measure ink-band top-to-top intervals (equal
  repeated glyphs only) versus the unadjusted rendering and
  requested interval with 1.5pt tolerance. Verify monotonic
  tight/normal/relaxed, and both opposite edge expansions of
  8/20pt, orientation-independent in the bitmap test. Preserve
  exact source bytes. GREEN requires three new PNGs, measured
  receipts, and independent review of actual padding direction.
  This is not arbitrary text baseline proof or WebKit parity.

Four new Apple-only RED methods cover contextual ratio / scaled
reference and direct parent provenance, heading minimum / local
spacing, mixed and explicit attachment preservation / identity
refusals, and actual pixel interval/padding witnesses. They fail
on deliberately nil-returning scaffold before any new measurement.
No prior test, production renderer, dependency or donor changed.
Expected Apple 79 portable + 61 native + 13 donor passes, four
new named RED failures (157 total starts). Compile/toolchain HOLD
is not RED. Linux remains 96 expected executions. Exact RED script
requires all prior font, paint and reading-width receipts, helper
paths, pins and named inventories, and emits checksummed return.
No iOS runtime/floor qualification, margin collapse, alignment,
indentation or compound/application integration yet. NR09B-C01 and
historical missing B.4b RED2 archive remain documented. No merge,
release, repin or canonical donor change.


## B.5b.2 native RED accepted / GREEN candidate

Exact RED af003e5c190fa1fe0198d48afd76628f1e2204a7, tree
721abc34b900fb86a2aaceece9392346f1963ef1, direct B.5b.1 GREEN parent
bc3b156d0556191c8945b313d18ab7f6e4b17750.
Owner RED archive SHA-256
7dd432d090cb35b858c99ad6ca74f46a0f244e3dda64099b5409d5c4231cb13f:
independently recomputed, matches sidecar; all 68 manifest payload
hashes match; no duplicate, unsafe or unlisted files. MacBook arm64,
macOS 27.3 (26C5035r), Swift 6.4.2/Xcode 27.2 (27B48). Root build
21.30s; 79 exact portable passes, 65 exact native starts, 61 prior
passes, exactly four new native scaffold failures at line 76 of the
new test file (nil preparation). 13 exact donor starts/passes.
153 prior passes + four expected RED, no unaccounted or duplicate
starts. Root exit 1 expected, exact RED verifier and all other
qualification steps exit zero, overall 0. All 32 PNGs independently
decoded; earlier native font, paint, reading and 15 metric receipts
passed; source tracked clean, two generated untracked locks only.
Linux job 141564575328: Swift 6.4.3, 79 exact portable + 4 highlight
+ 13 exact donor = 96 PASS. Hosted Apple job 141564575001 remains
Swift 6.1.2 preflight HOLD. Native RED independently accepted.

GREEN implements opt-in paragraph/heading vertical preparation:
actual block/inline indexed occurrence and heading role checks,
existing contextual font/leading/local-spacing projections and
qualified paint/attachment preparation. Requested baseline interval
uses the already scaled block reference font point size times the
leading ratio. Estimate natural interval using native hosting heights
of one and three identical attributed Text rows, fixed-size,
lineSpacing(0), difference divided by two. Reject invalid probes.
Additional lineSpacing is nonnegative; disclose retained native
minimum. Compare all resolved run font plans/Font requests and
named face identities to reference; mixed, legacy or attachment
cases keep natural/extra nil and expose diagnostics, retain paint
and omit the lineSpacing override. Homogeneous requests are not
proof of physical glyph-face equality or arbitrary script metrics.
Apply local top and bottom padding once, including explicit zero,
preserve existing HeadingView accessibility. No measurement in
body, no sibling margin collapse, no new attachment rebinding.
Generic native layout is still environment-dependent; controlled
homogeneous pixel witnesses are not a cross-renderer parity claim.

All 157 test methods, prior production renderers, dependencies
and donor unchanged. GREEN inventory 79 portable, 65 native,
13 donor. New qualification script checks prior native evidence
and three exact leading receipts, nonnegative additional spacing,
actual repeated-glyph intervals (1.5pt tolerance), monotonicity,
padding edge expansions, three native PNG headers and dimensions.
Actual native execution, decoding/visual review and independent
acceptance pending. iOS implementation path unqualified; no floor
change. Alignment, first-line indent, mixed-line/attachment leading,
sibling/container layout and complete document lifecycle still
open. NR09B-C01 and historical unreviewed B.4b RED2 archive retained.
No merge, release, dependency repin or ViewMarkdown integration.
