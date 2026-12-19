# NR09B table math producer admission candidate

Exact stacked consumer base: ef176ef04cac3755e18300120322c2307f20a768.
Previous producer: a0bb812c82225fe2e2d08c3bc2927e1b9f8f7d9b.
New producer: 0cbe61ebe8cc513dc314ea121020a7133eb913c1, merged Swift-GFM PR #16 into the typed
math AST feature branch, not main or a public release. The ordered
parents and tree c31a13ed96cbe6f0090e239631c815fff20413cb were checked.
CI 46444888906, CodeQL 46444888952, docs 46444888890 all passed on
the identical approved tree. The new revision must also resolve and
build in the actual consumer.

Retain disabled and enabled (table excluded) as existing exact parser
profiles. Add explicit enabledIncludingTableCells, mapped only to
the producer's decodedCellContent overload. Carry MarkdownMathOrigin
through PreparedFormula; decoded cell TeX is not an editable source
slice. The original source remains byte-exact and occurrence IDs
remain revision-local. Existing request equality separates the new
profile. No second grammar, no change to default math mode, no native
resource authority or automatic formula/image rebind.

Three new portable witnesses: actual typed table formula projection,
decoded pipe/source provenance and role path; literal raw pipe split,
code/image/link exclusions and existing profiles; distinct cache
identities. Existing tests unchanged. Current CI explicitly verifies
the new lock AND clean checkout for each package closure. Historical
NR07/08/09A pin verification remains intact. Expected 103 portable,
6 highlight, 17 donor methods. Native table candidate and existing
Apple-only tests remain separate gates; no Apple UI qualification
or main merge implied. The hosted Apple toolchain HOLD is unchanged.
