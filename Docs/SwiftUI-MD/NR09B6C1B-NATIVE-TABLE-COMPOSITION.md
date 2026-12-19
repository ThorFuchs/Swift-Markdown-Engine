# NR09B.6c.1b — native measured tables (RED)

Stacked on the exact accepted portable shared-track allocator. The owner
requires native table composition and actual image/math cell attachments.

Native v2 preparation accepts the actual indexed table, selection, host
usable width and explicit occurrence attachment map. It reuses semantic
paint per cell. Refuse mismatched revision, unsupported legacy profile,
invalid shape or measurement/budget; a host must preserve the previous
visible fallback. Unknown attachment IDs are errors, never silently
ignored. No resource loading, formula parsing, provider execution or
image stretching in table preparation or view body.

Measure actual intrinsic cell text (with admitted attachments) outside
body using native hosting layout. Preferred width includes 2x inline
padding. Minimum width >=32pt and >= largest bound artwork width +
2x padding. Allocate all tracks via B.6c.1a. Remeasure cell heights at
assigned usable widths; row height is maximum cell height plus 2x
block padding. Table origin starts after outer rule; one horizontal
separator between rows; no internal vertical rules. Bound cells and
aggregate extents; no silent truncation. Native exact reflow and
noncompliant child overflow still require observed witnesses.
Apply table surface below whole row surface below each cell surface.
Render each row gradient exactly once at full shared row width. Preserve
physical GFM cell alignment independent of inherited layout direction.
Content view is full content; wrapper owns scroll viewport and local
before/after. No measurement in body or sibling margin collapse.

Two Apple RED methods: actual indexed cell image binding + min-width
overflow (current producer table dollar text remains literal), and
whole-row gradient/even-row transparency/independent cell paint at
three columns under RTL surroundings. Three new PNGs expected in
GREEN. A future admitted typed math cell is handled by same explicit
inline attachment path; no dollar-source inference. Separate automatic
catalog/rebind integration and upstream table-math gate required.
Current APIs deliberately nil/clear. Native B.6b RED/GREEN evidence
still open; no source/renderer/pin change to prior qualified paths.

## Native implementation candidate (not accepted)

The existing two Apple-only RED witnesses are unchanged. The candidate
adds actual native intrinsic/wrapped measurement, shared track allocation,
exact per-cell attachment binding, single full-row layer and independent
cell surfaces, outer/inter-row rules and physical alignment. It bounds
measurement at 4,096 actual cells and the existing 65,536-point extent
budget; refusal preserves the host fallback. Fixed-width hosting measures
the native view rather than a separate font estimate; noncompliant
child drawing/overflow and the actual visual assertions remain open.
No automatic table catalog or Swift-GFM repin, no math syntax inference,
no Apple qualification claim. Hosted Apple toolchain HOLD means native
RED must be observed on the exact preceding source and GREEN on this
candidate before acceptance. No main integration.
