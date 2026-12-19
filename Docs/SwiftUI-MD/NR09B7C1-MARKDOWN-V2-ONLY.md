# NR09B.7c.1: native presentation admits only markdownV2

Owner decision (NR10, 2026-12-09): admit only the `markdownV2` role
profile and refuse V1 explicitly.

## Scope

- `NativeSemanticSequenceRenderer.prepare` and `prepareFocused` (and
  through them the reader navigation and the semantic session) throw
  `NativeSemanticProfileRefusal.markdownV1` for a V1 selection before any
  measurement.
- The semantic session publishes that refusal as an explicit failure. It
  does not publish a legacy presentation, and the source request is
  conserved.
- The V1-only legacy dispositions `legacyTableProfile` and `legacyProfile`
  are removed from the native renderer. `deferredSemanticLeaf` remains
  until the legacy preview is replaced (NR09B.7c.2).

## Limitations

- The portable Core wire mirror still decodes and projects V1 themes.
  These are donor-faithful qualification surfaces, not a native admission.
- Isolated native component renderers (typography, paint, marker, table)
  remain profile-agnostic projections of their inputs. Only the native
  document presentation is the admission boundary.

## Tests

Native inventory goes from 104 to 105. Three existing witnesses now expect
the refusal instead of legacy dispositions:

- `nr09bIntegratedRecursiveRendererRefusesInvalidWidthForeignBindingAndUnsupportedCompound`
  (whole and focused)
- `nr09bSemanticRawHTMLBlockShowsExactSourceInCodeTypography`
- `nr09bSemanticSequenceRendersCodeRuleAndMathWithoutLegacyLeaves`

New: `nr09b7SemanticSessionRefusesMarkdownV1Explicitly`.

RED scaffold: the refusal type exists but is never thrown. Expected RED:
native 105 start, 101 pass, and the four witnesses above fail. Portable is
unchanged at 112. No dependency, pin or platform floor changes.

GREEN throws the refusal in the single subtree preparation engine before
width validation, and removes the V1 table and leaf branches. The session
publishes the refusal description as is. The native result is confirmed
only by macOS CI.

## Observed CI evidence

- RED `60d02ac` on macOS: native 105 start, exactly the four predicted
  witnesses failed. Portable passed 112/112. Linux passed.
- GREEN `7b7f262`: macOS and Linux both green.
