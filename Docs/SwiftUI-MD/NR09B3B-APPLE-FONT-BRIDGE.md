# NR09B.3b — native font bridge (RED)

Exact portable-accepted B.3a basis 23cf821f11322f0242158d8e2e1ce678a26803d2,
tree 80c93d68e37d9e34f38abd7cad08c668dcb8bdc8. Linux job 141372907527
passed 64 root + 4 highlight + 8 actual donor methods. Hosted Apple
preflight HOLD, no B.1–B.3a Apple regression inferred.

## Proposed point/roster policy

Use one native logical point per already-scaled logical CSS pixel for
this reading UI. This is an explicit native mapping, not 96dpi/72pt
physical equivalence, CSS computed parity, backing scale or Dynamic Type.
No further textPercent or per-ancestor scaling. Retain requested
absolute 400/500/600/700/900 and slant independently of actual face.

Use the six named canonical families (Georgia, Helvetica Neue, Menlo,
Avenir Next, Times New Roman, Arial) and the closed generic designs:
systemSans/sansSerif -> system sans, serif -> system serif,
monospace -> system monospaced. Named fallback respectively follows
the exact donor CSS serif/sans-serif/monospace family sequence. Generic
designs are Apple approximations, not identical cross-renderer faces.
Portable plan consumes explicit installed family inventory, no I/O.
Native resolver verifies actual installed named face family independently
before handing it to SwiftUI, retains actual PostScript name when
verified, otherwise falls back with an explicit diagnostic. Do not
claim exact physical weight/slant merely from a requested trait.

## First opt-in native boundary

Resolve each displayed occurrence from its revision-scoped ordered
context and full admitted selection outside view body. Apply the font
to native attributed segments without reapplying InlineTraits bold or
italic. Preserve legacy color/decoration policy until B.4. Reserved
or outside-profile semantic roles do not acquire editable typography;
legacy fallback appearances for rich/opaque placeholders remain
explicit. Rich attachments use existing occurrence admission and
shared native contiguous text assembly, never an alternate parser.
No implicit font download, font file access, URL activation or resource
grant. Expose per-occurrence font resolution receipts; retain complete
selection and revision. Refuse foreign context and existing invalid
attachment binding. B.6/B.7 must integrate into full prepared-document
lifecycle (including automatic math/image rebinding), not just standalone
inline preparation.

## RED

Three new portable font-plan methods and five macOS-native methods:
closed roster/fallback, generic design, size/weight/slant; actual
generic and named-family bridge, ordered attributed fonts, explicit
attachment rebinding and real ImageRenderer width/ink. All new APIs
are deliberate nil-returning scaffolds, no native renderer changes.
Existing 64 portable, 45 native, 8 donor and all adapter methods
unchanged. Expect 64 prior portable passes + 3 new failures; on supported
Apple host additionally 45 prior native passes + 5 new failures.
A compiler/toolchain error is HOLD, not RED. Do not count a stubbed
portable prerequisite as proof of physical font behavior.
Use Scripts/qualify-nr09b3b-red.sh EXPECTED_SHA on macOS for a
checksummed exact-source RED return with named method reconciliation.
Hosted Apple currently cannot compile. GREEN must implement and run
both portable and Apple witnesses; actual layout PNGs and receipts
are required before native acceptance. NR09B-C01 remains open;
no merge, release, donor change, pins change or app integration.


## RED1 return review / RED2 compile repair

Exact RED1 992ea0d840703f93d3196d8861e810eee55ebac8,
tree 445137172a7978e66b9eb755ef3db16b8b269910.
Independent outer archive SHA-256:
984d4ce06a93eab258c980726beb0d90368d4ef6fa3d872569c64969127f8f11.
All 19 manifest payloads match, no unlisted files. MacBook arm64,
macOS 27.3, Xcode 27.2 build 27B48, Swift 6.4.2. Exact source,
donor identity and pre/post pins PASS, 8 donor methods started and
passed. Root test build failed before any test ran: four throwing
prepare calls inside require macro expansion and one recursive nested
require in the new native test file. Root disposition HOLD, correctly
rejected by inventory checker. No native regression or native RED
acceptance inferred. Two untracked generated Package.resolved files only.

Linux RED1 job 141375945859 (Swift 6.4.3) compiled and ran 67 methods:
64 preceding passes and precisely three expected new font-plan failures.
Portable RED accepted; no additional tests inferred from skipped steps.

RED2 separates throwing calls from optional assertions and extracts
the nested metrics requirement. No assertion, fixture, method identity,
production scaffold, dependency, donor, checker or qualification
script behavior changed. Rerun exact-source qualification on Apple;
do not advance to GREEN until expected compiled native RED is observed.


## RED2 accepted / GREEN candidate

RED2 archive SHA-256 30726163c977a20c848ce281a8c8b394a05f352ac3f4c6721393c501ff86d63c.
49/49 payload hashes match; no extras. Exact aa6f2bfaf67e361b3ac7681a40e6cfe2bbcd032c
tree 931d7342d6c3e4c160a7d5396a6157c8bab989a8. MacBook arm64 macOS 27.3,
Xcode 27.2 build 27B48, Swift 6.4.2; build 13.57s; 50 native starts,
45 prior passes, 5 expected RED; 67 portable starts, 64 prior passes,
3 expected RED; 8 donor passes. 125 total methods, 117 passes, exactly
8 scaffold failures. Qualification exit 0, tracked sources clean,
two untracked generated lockfiles; 19 prior PNGs decode. Existing
CoreGraphics negative PDF diagnostic retained.

GREEN implements the closed plan and 1 logical px to 1 logical point
native policy. Inventory captured once per explicit preparation.
Core Text descriptor weight/slant requests are approximate; verify
actual family and PostScript name and round-trip by name before using
SwiftUI fixed-size custom font. faceNotVerified is explicit, including
generic design, because no physical weight/slant or actual SwiftUI
glyph-face inspection is claimed. No font registration/downloads.
Per-preparation path/font caches. Shared attachment assembly with
semantic font override, no legacy traits reapplied. Rich/opaque and
v1 inline-code placeholders keep legacy fonts with explicit diagnostic.
Color/decoration legacy until B.4. No automatic legacy rebinding
plan for this opt-in path; B.6/B.7 own document integration.

All 125 RED2 methods retained, two new native controls for inconsistent
plans and fallback/v1 behavior. Inventory 67 portable, 52 Apple-only,
8 donor. Focused GREEN script checks named family receipt and native
wrap PNG headers/dimensions, in addition to actual SwiftUI test ink.
No existing test assertions, manifests, pins or canonical donor changes.
Actual GREEN execution and Apple qualification pending. NR09B-C01 remains
open. No merge, release, app integration or cross-renderer parity.


## GREEN1 return / GREEN2 qualification-only repair

Owner-supplied GREEN1 archive SHA-256
e36d7292cc661e7c5d0e29e3f620d2a14b3bdf01c75900b11ac4f06ef6e75ab0.
Independent outer receipt and 12/12 manifest payload hashes match;
no extras. Exact 08e7626725cd0447f07a86943f5aaa1f15ec460b, tree
10af5957b0f8b9d2b1e876dd840e39d8838fac23, direct RED2 parent.
MacBook arm64, macOS 27.3, Xcode 27.2 (27B48), Swift 6.4.2.
Toolchain, donor generator, root/witness resolution and tracked
source checks exit 0. Checker self-test and both pin checks exit 2:
the script invokes nonexistent verify-nr09b3b-green-evidence.py.
Neither root nor donor tests started; no new native PNG receipts,
qualification exit 1, two generated untracked lockfiles. HOLD,
not a test failure or an Apple GREEN result.

The identical GREEN1 implementation passed Linux job 141386602555:
67 exact portable root methods, 4 highlight and 8 exact donor,
79 executions; new font-plan tests and pin/generator checks PASS.
Hosted Apple job 141386602824 held at Swift 6.1.2 preflight.
Portable scope accepted on GREEN1 only.

GREEN2 corrects the five stale helper references to the existing
verify-nr09a-evidence.py for self-test and root/witness pin checks.
Current NR09B inventory and native receipt checkers stay unchanged.
New early helper-path validation checks all literal script references
and the existing checker self-test is a gate before dependency
resolution. No production source, test, pin or donor changes.
Rerun exact GREEN2 qualification on supported Apple toolchain.


## GREEN2 Apple return / GREEN3 narrow font-request repair

Owner GREEN2 archive SHA-256
b8b0928275c11b5fbafde5affdc0a5fc3b32d3dd8d7255a9b1432f313cd19fff;
independently recomputed, matches supplied sidecar. 55/55 manifest
payloads match, no unlisted payloads. Exact
f27c2ba1eb4063debc92b094d0429ca40fd60ddb, tree
702f72e5ca17ddae9a9e220e26a2512e87ce2a3f, parent GREEN1.
MacBook arm64 macOS 27.3 (26C5035r), Xcode 27.2 (27B48),
Swift 6.4.2. Build complete 21.30s. 67 portable passes; 52 native
starts / 51 passes / one failure; 8 donor passes. All 127 method
identities accounted for, 126 passes. Root test and root inventory
exit 1; overall qualification exit 1. All other recorded steps
exit 0, including named-family and layout evidence; two generated
untracked lockfiles only. All 21 PNGs decoded. Named Core Text
family receipt 6/6; wide 664x83, narrow 214x229; independent image
inspection confirms visible glyphs and wrapping (7044/7099 pixels
below 160 in all RGB channels, alpha above 200). No glyph-face,
physical font-weight or cross-renderer parity claim.

Only failing assertion:
nr09bNativeFontResolutionUsesGenericDesignAndReportsFallback,
NativeSemanticTypographyTests.swift:31,
resolved.font == Font.system(size: 25, weight: .bold).italic().
The implementation explicitly passed design: .default instead of
omitting the design argument. The observed inequality establishes
a SwiftUI Font value mismatch, not a measured glyph difference.
GREEN3 uses the exact ordinary system-font request already required
by the existing witness for systemSans (including sans fallback),
and retains explicit serif and monospaced designs, weight/slant,
all diagnostics, named-family resolution and assembly. This is a
narrow production correction, not a weakened test. Actual Apple
confirmation still required; no inferred GREEN. All test methods,
dependencies, donor, qualification scripts and prior scope unchanged.
NR09B.4 remains gated on successful Apple return; NR09B-C01 remains open.
