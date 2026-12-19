# NR09B.6b.2 — marker formatting and native marker painting (parallel RED)

Separate the label from actual placement. Preserve the indexed item ID,
structural ordinal/delimiter and typed read-only checked state. No source
counter rewrite, source scanning, synthetic occurrence or link activation.

Portable formatter: disc/circle/square typed shapes; decimal, decimal-leading-
zero, bijective lower/upper alpha for positive ordinals, subtractive Roman
for 1...3999. For out-of-domain alpha/Roman use decimal with an explicit
fallback flag. Preserve the backend delimiter period or parenthesis as a
native policy (CSS counter suffix parity is not implied). Reject mismatched
ordered/bullet kinds. Safe at Int.min/Int.max; never abs(Int.min).

Native marker preparation resolves only ordinary marker font/foreground
from the existing B.6a request with the qualified native resolver. Ordered
text stays inert; no forced monospaced digit trait or new font resolver.
Bullet shapes are explicit native geometry with a proposed diameter/side
0.4 times the once-scaled marker point size; open circle uses an inset
stroke (1 logical point), disc/square solid. Distinct actual pixel tests,
not a dependence on Unicode bullet glyphs. Marker position, shared
column width and inline inside-marker placement are a later container gate.

V2 typed task marker uses exact scaled size and local foreground/surface;
styled checkbox is a read-only painted square, 1pt inset border, 2pt
radius, native check path when checked, no Button/Toggle. Reuse native
surface renderer for admitted solid/gradient; this RED tests solid,
gradient angle/composition in full marker layout remains a separate
witness. V1 retains legacy checkbox plus ordinary ordered marker as
specified by B.6a. No checkbox inferred from literal [x].

Two portable RED methods, two Apple-only RED methods. Actual native
witnesses render three shapes and checked/unchecked controls at 2x;
measure dimensions, interior check ink and retained fill. Later GREEN
requires all five PNGs and independent review. Tests depend on actual
B.6a list projection, whose GREEN is separately gated. Nil preparation
scaffold only, no native rendering acceptance. No prior API/test,
dependency, donor source, PR #15 head or application change.
