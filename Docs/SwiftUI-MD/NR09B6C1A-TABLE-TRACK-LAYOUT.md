# NR09B.6c.1a — shared table tracks (portable RED)

Stack on the exact B.6b candidate efedb142f58e77909e1c64053ecaaab6db05a89e
and its separate NR10 source inventory. PR #16's native RED and GREEN
returns still need independent review; this new stack does not claim
that acceptance. Exact Linux 90+4+17 = 111 already PASS at base.

First solve width allocation in a portable, deterministic boundary;
native intrinsic measurements and actual row heights are separate.
This is a proposed native table policy, not WebKit's auto-table
algorithm. Use v2 fill-available or maximum-logical-pixels request,
1 logical px -> 1 logical point under the admitted native policy.
The caller supplies actual available width and per-column preferred
and minimum widths (including the cell's inline padding, excluding
the table's two outer rules). No new source cells. Legacy v1 uses
the existing native compatibility table; this allocator refuses
legacyIntrinsic rather than inventing v2 geometry.

1. Viewport = availableWidth for fill, min(availableWidth, measure)
   for a maximum. Require finite positive width and positive
   ruleWidth; viewport must leave positive interior after both rules.
2. Desired interior = viewport - 2*ruleWidth. If it is at least
   the sum of preferred widths, distribute surplus equally.
3. Otherwise, when interior is at least sum of minima, retain
   each minimum and allocate the remainder proportional to
   its preferred-minus-minimum capacity. If all capacities are
   zero, the expansion case already applies. Keep exact track order.
4. If interior is smaller than the sum of minima, retain all
   minima and explicitly require horizontal scroll. Viewport stays
   capped; actual content width grows. No clipping/truncation of
   table columns as a substitute for an overflow policy.
5. Column origin starts at ruleWidth and advances by preceding
   widths. No internal vertical rules in this policy; horizontal
   separators and measured common row heights follow next. Exact
   arithmetic within stated floating tolerance; no negative tracks.

Bound allocation to 256 columns and finite logical extent 65,536,
including aggregate preferred/minimum width plus rules and final
content width. Reject invalid or mismatched arrays, empty lists,
nonpositive/NaN/infinite input, preferred below minimum and invalid
cap. These are explicit proposed resource limits, not producer limits.
Later native preparation must report budget refusal and preserve all
source/content through the previous native/fallback path; never drop
columns silently. No new public runtime dependence.

Four new portable RED witnesses: expansion with exact origins,
proportional shrink and cap, explicit scroll/minimum behavior and
budget/bad-input controls. Nil scaffold fails only these methods.
Expected Linux 94 distinct root starts, 90 prior passes, four
new RED failures. Prior tests/pins/donor unchanged; checker unchanged
until GREEN. Native regression for previous B.6b remains open.

Next B.6c.1b: actual native cell text preparation using existing paint
with exact occurrence attachments; measure preferred per-column
width, allocate tracks, measure all row heights at assigned widths.
Draw one row surface per full row, cell surfaces above, table surface
under all, outer rule and horizontal row separators, physical source
alignment even with RTL surroundings. Native PNGs must distinguish
whole-row gradient from restarted cell gradients, even-row
transparency, local cell paint and rule geometry. Explicit overflow
must retain full content; source/occurrence/style identity conserved.
No native measurement in this portable stage, no native table
acceptance, merge, app/editor integration or repin.

## RED observed / GREEN candidate

Exact RED 2e2dc2a91c295e2a54da510159b882309f29f5c6, tree
4a7351b3d49397b683e418fd304b2dfb9b81ef25. Linux job 141870704951:
Swift 6.4.3, build 51.14s, 94 distinct starts, 90 prior passes and
four exact scaffold failures (four issues), 0.965s. No unaccounted
starts. Hosted macOS did not qualify. GREEN implements the proposed
bounded width allocation without native measurement or changes to
prior tests. Expected 94 portable + 4 highlight + 17 donor = 115 Linux
executions; 69 native unchanged. Actual GREEN execution pending.
