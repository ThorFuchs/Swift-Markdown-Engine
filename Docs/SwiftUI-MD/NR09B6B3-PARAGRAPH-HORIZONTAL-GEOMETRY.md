# NR09B.6b.3 — contextual paragraph alignment and indentation (parallel RED)

Portable actual indexed paragraph requests. Direction-relative alignment
start/center/end/justify, explicit owner or baseline start; use nearest
admitted ancestor alignment. A direct paragraph of an ordinary/task
item adopts that item's own explicit alignment (if any), preserving
the disclosed native same-element task overlay; a paragraph deeper
inside a quote can set its own alignment. Missing paragraph alignment
inherits; explicit start remains distinguishable. Direct list paragraph
first-line indent always zero, regardless of paragraph declaration, as
pinned donor rule. Outside that exact context, fixed rem/px paragraph
indent, explicit zero distinct from absent baseline zero; no text zoom.
Reject wrong block kind or foreign occurrence. Table physical source
alignment is a separate channel, never replaced by paragraph alignment.

Native scope: opt-in paragraph preparation combines B.5b.2 qualified
vertical paint/geometry with this horizontal request. Start/center/end
map to native multiline alignment and available-width placement.
Do not promise SwiftUI justification; preserve requested justify,
explicitly diagnose and use start. Positive first-line indent is a
separate native layout problem: initial LTR start-aligned homogeneous
ordinary text only, no rich/legacy attachments or mixed glyph claims.
Use a layout-only reservation or an independently verified native
layout seam; do not prefix source spaces or apply whole-block padding
as a false first-line implementation. Retain source, attributed text
and accessible text; no new editable source token or occurrence ID.
Centered/end/justify, rich and unsupported metric cases explicitly
defer positive indent and retain existing content. Bidi, automatic
wrap/attachment and arbitrary mixed-line calibration require follow-up
before promoting general native support.

Two portable and two native RED methods. Actual ImageRenderer
witnesses measure controlled three identical glyph rows at 2x, in
start/center/end alignment, and compare original/indented row positions
(only first shifts by 20pt; two later rows unchanged, total height
conserved). Require three alignment PNGs and one indent PNG at GREEN;
inspect visual order independently. Explicit justification and indent
deferral remain visible in receipts. No claim of actual native
implementation yet; nil scaffolding. No legacy renderer/test or
dependency/donor changes, app integration, merge or CSS parity.
