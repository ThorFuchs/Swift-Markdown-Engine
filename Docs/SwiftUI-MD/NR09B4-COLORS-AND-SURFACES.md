# NR09B.4 — semantic colors and surfaces

## Intake

Exact accepted B.3b GREEN3 commit 4100e5a2ea320d7f2401cbc341fe7bf16ec0b2a6,
tree 9aa646e8989363967e87cf2b12c93c9beb3abac8.
Apple return SHA-256 590d9085b789851135d62c3f8e1412ca77559fd6a69c5be12965795bf03d49e2:
55 manifest payloads, 67 portable + 52 native + 8 donor methods passed,
all qualification exits zero, 6/6 named families, actual native wrap/ink
receipts (664x83 / 214x229). Linux 67 root + 4 highlight + 8 donor
executions passed. Hosted Apple remains toolchain HOLD. Scope is opt-in
inline font projection, not automatic document rebinding or renderer parity.
NR09B-C01 remains open.

## B.4a RED: portable paint contract

Foreground is inheritable and follows the shared property-level cascade,
including ordered inline roles, explicit immediate parent overrides,
approved task overlay and table row/cell precedence. Preserve declaration
provenance, mode, opaque RGB values and profile activation. Reject the same
invalid body-root/paper paths as typography. A logical inherited color for
an inactive leaf does not authorize overriding the legacy rich fallback.

Surface paint is local to the role, not a text inheritance property:
- Document paper is the selected mode's canonical paper, a special paper
  channel rather than inherited text foreground.
- For active surface-capable roles retain explicit solid or ordered
  two-stop values including the original signed degrees.
- Canonical absent quote/code surfaces use the mode paper/code palette;
  other admitted surface roles have a transparent local paint default.
  Preserve explicit paint vs palette defaults even when RGB matches.
- Distinguish not-applicable, outside-profile and reserved from transparent.
  For roles without a surface property return notApplicable before profile
  checks (paper is the explicit special channel).
- A tableBodyRow surface describes the admitted local odd-row paint value,
  NOT all body rows. Actual alternating rows and cell/row/table compositing
  remain later native layout work. No copying row paint into cell text.
- Reading font scale is not a color or surface adjustment.
- No CSS parsing/execution, token resolution, contrast adaptation, arbitrary
  gradients, native geometry or font changes. No second cascade.

Five independent portable Swift Testing methods specify these boundaries.
Deliberately nil/notApplicable scaffolding is RED only. Expected Linux
67 preceding passes and five named new assertion failures; compile or
toolchain errors are HOLD. Native rendering is unchanged; existing
inventory checker stays exact for B.3b until GREEN expands it.
Actual donor differential emission witnesses and qualified GREEN follow RED.

## B.4b / later native work

After portable RED and GREEN: project actual sRGB colors and supported
surfaces to SwiftUI using the qualified native typography path. Preserve
explicit local paint and ordered gradient stops. Native angle/aspect-ratio
geometry must be specified and witnessed; donor CSS maps zero native
degrees to 90 CSS degrees, not a claim of SwiftUI geometric equivalence.
Qualify light/dark paint, actual pixel sampling and wrap. Text decoration
propagation (explicit none vs inherited underline, mandatory strike) and
rich/inactive fallback limitations must be explicit before B.4 closure.
Keep legacy API behavior and attachment identity; no automatic link or
resource activation. Compound geometry and row/cell surfaces integrate
with B.6/B.7; full parity remains NR09D. No app integration, merge,
publication, release, canonical donor change or dependency repin.


## B.4a RED observed / GREEN candidate

Exact RED 6b5baee740cfadbac1400beebe0446a85337bfbc, tree
5aa5907d2780dfbd4809d5a0922e613d69f2f4ea. Linux job 141451682847:
Swift 6.4.3, build 36.62s, 72 starts, 67 previous passes, exactly
five new methods failed with 16 expected scaffold assertions,
no unaccounted starts. Hosted Apple toolchain HOLD; downstream
steps skipped on RED. Portable RED accepted.

GREEN resolves foreground via existing SemanticTextContextDeclarations
owner lookup (including immediate parent overrides and approved task
overlay); the body's explicit foreground, not an auxiliary palette ink,
is authoritative. Local surfaces reuse the snapshot property capability
classification, retain all explicit values without angle conversion,
and use the donor's paper/code defaults and transparent local absence.
The document paper channel remains separate. No second cascade.
No native renderer changes; no actual gradient geometry/compositing
or text-decoration behavior claimed by this portable projection.

All five RED methods and all previous tests unchanged. Two additional
actual canonical donor emission witnesses cover both profiles/modes,
distinct body foreground versus palette ink, ordered color declarations,
direct quote inheritance, explicit-versus-default surfaces with the same
color, pre-code transparency, and v2 odd-row gradient emission and cell
locality. The signed -35 native angle remains unchanged in the portable
value while the donor emits 55 CSS degrees. Not computed WebKit parity.
Updated exact inventories: 72 portable, 52 Apple-only, 10 donor.
GREEN execution pending. B.4b native paint remains a separate gate.
NR09B-C01 and full lifecycle/compound integration remain open.


## B.4a portable acceptance / B.4b RED candidate

Exact B.4a GREEN 3a735df1a6252998dac80a9dc2c60f93f670e736, tree
c7f2954629098a6faa1111da60c7e890d9639f58. Linux job 141453083463:
Swift 6.4.3, 72 exact root passes (all five previous RED methods),
4 highlight and 10 exact canonical donor passes; 86 executions.
Generator and pins PASS. Hosted Apple remains Swift 6.1.2 HOLD.
B.4a portable accepted, current Apple regression independently open.

B.4b is opt-in native paint, separate from automatic document integration.
Add three portable RED witnesses (decoration coverage, cardinal and
aspect-ratio gradient axes) and five native RED witnesses (colors/fonts/
decoration, explicit inline surfaces and legacy fallbacks, attachment
conservation/foreign context refusal, actual surfaces and text pixels).
Deliberate nil-returning boundaries are not implemented paint.
No previous test method, production renderer, pin or donor changed;
three additional core methods appended to existing paint test file.

Semantics:
- Project opaque RGB explicitly in native sRGB, no contrast or appearance
  adaptation beyond the admitted selection. Use the qualified font
  projection and shared contiguous-text/attachment assembly. Do not
  reapply commutative font traits. No link attribute or automatic rebind.
- Decoration is ancestor paint coverage, not last-declaration inheritance:
  explicit none introduces no line but does not erase an ancestor's
  underline. Repeated underlines retain sources. Nil link introduces no
  implicit UA underline in this native contract. Strikethrough remains
  structural in v1/v2. Run-local single underline/strike is an explicitly
  diagnosed approximation of ancestor color and continuity; no CSS
  prefers-contrast media behavior or WebKit default claimed.
- Local inline code solid fill uses SwiftUI's backgroundColor attribute.
  Padding/radius is deferred (diagnostic), gradients are retained as
  requested values but explicitly unsupported in inline text. Do not
  substitute the first stop or grant a new editable property. V1 code
  and reserved rich/opaque leaf paint remain legacy with diagnostics.
- A local standalone surface supports paper, palette default, explicit
  solid and two-stop gradients; transparent is a no-ink view. Refuse
  outsideProfile/reserved/notApplicable. No implied table stripe or
  row/cell compositing, which remain B.6.
- Axis uses actual width/height in logical coordinates: direction
  (cos(theta), sin(theta)), y down, 0 right, 90 down. Half projection
  span = (abs(dx)*width+abs(dy)*height)/2, endpoints around the center.
  Non-square rectangles preserve angle; endpoints may leave the bounds.
  Reject nonfinite/nonpositive geometry and angles outside [-360,360].
  This is the proposed native policy, not a physical renderer parity
  claim. Actual pixel checks include solid, both horizontal directions,
  wide/tall and a noncardinal gradient. Native interpolation fidelity
  and block/container integration are not inferred from axis values.
- Explicit attachment binds remain the existing bounded admission.
  Preserve fallback text, resolved fonts, source bytes and revision.

Expected Apple RED: 72 prior portable + 52 prior native + 10 donor
passes, three new core and five new native failures (142 starts).
A compiler/toolchain failure is HOLD. Run the exact-source
Scripts/qualify-nr09b4b-red.sh EXPECTED_SHA; it checks named RED
inventory, helper existence, prior B.3b native evidence and pins, and
produces checksummed archive. Expected Linux RED 72 prior passes,
three new failures. Current historical GREEN inventory checker remains
72/52/10 until GREEN. Later GREEN must retain all witnesses, extend
inventory and require nine new PNGs plus measured receipts; inspect
real images independently. No merge, release, donor change, repin or
ViewMarkdown integration; NR09B-C01 remains open.


## B.4b RED1 review / RED2 compiler-budget repair

Owner RED1 archive SHA-256
9a5d983f209d8ddfd708804625a60ce7a54361d08625264b58155b403ec81460.
Independent receipt and all 22 internal manifest payload hashes match;
no duplicate, unlisted or nonregular payloads. Exact
5a55e022384b2cdc6f51fec7f7d43dd12a8d6925, tree
54773f6db4a8085c8badb17e804e5ac470eb4355, direct B.4a GREEN parent.
MacBook arm64, macOS 27.3 (26C5035r), Swift 6.4.2, Xcode 27.2
(27B48). Helper paths, toolchain, donor generator, checker self-test,
root/witness resolve and pre/post pins, tracked-source check all PASS.
10 exact donor methods PASS. Root compiler error at
NativeSemanticPaintTests.swift:223:16: expression type-check budget.
Zero root test starts. Root exit 1, RED inventory exit 1 (missing
test process), previous native witness exit 1 (missing family receipt),
overall qualification exit 1 / NR09B4B_HOLD. No Apple RED inferred.
Only two generated untracked Package.resolved files.

Linux RED1 job 141458905288 independently observed 75 starts,
72 prior passes, exactly three new scaffold assertion failures,
Swift 6.4.3, build 25.49s, test 0.499s. Portable RED accepted.

RED2 replaces the single compiler-heavy pixel filter with explicitly
typed channel differences, alpha and an integer count in a loop.
For every pixel this preserves exactly the same three inclusive RGB
tolerance comparisons and alpha >= 250 condition; no test assertion,
fixture, threshold, method identity, production scaffold, dependency,
donor or qualification script changes. Actual Apple compile and named
RED reconciliation required before GREEN implementation.


## B.4b RED2 portable observed / owner-reported Apple / GREEN candidate

Exact RED2 d5383bda88f2db2a9089bca43614f2288761dd86, tree
91bea791a11359889aec82db7a4649ea71de0bc4. Linux job 141467052213:
Swift 6.4.3, compile 37.44s; 75 starts, 72 prior passes and all three
expected scaffold failures, 0.631s, no unaccounted starts. Portable
RED2 independently accepted. Hosted Apple preflight HOLD. Owner
reported successful corrected Apple run and explicitly directed
continuation. RED2 Apple archive/sidecar not yet provided; exact
native method reconciliation and checksummed RED2 receipt remain
unverified, not a formal independent native RED acceptance.
Proceed with GREEN candidate under that owner authorization; record
the qualification exception, do not infer native test counts.

GREEN:
- Implement portable angle axis, finite/positive geometry and canonical
  angle guards. Use actual rectangular projection span; reject
  nonrepresentable/degenerate results. Decoration accumulates admitted
  underline source occurrences and structural strike, no second
  color cascade and no implicit UA default.
- Extract the already-qualified font resolution helper without changing
  font requests, fallbacks or public typography path. Both explicit
  renderers use shared contiguous-text/attachment assembly exactly once.
  Paint applies the logical foreground with explicit native sRGB and
  local run underline/strike, with flattening disclosed. Solid inline
  code fill via attributed background; inline gradient retained as
  unsupported with no replacement color. Preserve legacy rich/opaque
  and v1 code behavior, including font and foreground. Never attach
  a block/row/cell surface to ordinary inline text. No link activation.
- Local surface view uses Color for solid/paper and Canvas gradient
  shading with actual point coordinates, preserving stops and angle.
  Transparent no-ink; inactive cases refuse. Direct standalone public
  input rechecks RGB/angle domain. No row stripe placement, exact
  cross-renderer interpolation/decoration or full document lifecycle
  claim. Existing legacy APIs unchanged.
- All 142 RED2 methods retained. One additional actual donor declaration
  witness covers explicit none/underline, absent link decoration and
  v2 structural strike across modes/profiles; does not claim computed
  WebKit behavior. Exact inventories 75 portable, 57 native, 11 donor.
- GREEN script based on the successful B.3b script, using current exact
  inventories and prior typography receipts, plus nine required native
  paint PNGs and text/surface execution receipts. Helper paths verified
  against candidate tree. Actual compilation, execution, visual review,
  and independent native acceptance still pending.
No donor edits, repin, merge, release or app integration. NR09B-C01
and all declared deferred paint/geometry/compound limitations remain.
