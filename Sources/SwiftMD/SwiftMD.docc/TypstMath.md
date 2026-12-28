# Native Typst math with SwiftMathTypst

Write formulas as Typst math, with equation numbers and shared macros, using
Swift-Math-Engine.

## Overview

Typst does not read TeX. `TypstWriter` in `SwiftMDTypst` asks the host to
translate each formula and inserts the result as Typst math. Swift-MD does not
depend on a math engine: the host passes a function, `TypstWriter.MathRenderer`,
and can implement it with `TypstMathEngine` from Swift-Math-Engine's
`SwiftMathTypst` product.

Add Swift-Math-Engine to the host, next to Swift-MD:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Math-Engine.git", from: "1.0.0-rc.2"),
```

Then connect the engine to the writer:

```swift
import SwiftMD
import SwiftMDTypst
import SwiftMathTypst

let engine = TypstMathEngine()
let writer = TypstWriter(math: { request in
    let options = RenderOptions(macros: request.macros, globalGroup: true)
    let result = try engine.render(request.tex,
                                   mode: request.display ? .display : .inline,
                                   options: options,
                                   policy: .approximate)
    return TypstMath(body: result.body, tag: result.tag,
                     isExact: result.fidelity == .exact,
                     notes: result.diagnostics.map(\.message),
                     macros: result.macros)
}, preamble: TypstFontPreset.ibmPlex.preamble)

let output = try writer.write(try SemanticDocument(markdown: markdown), artifacts: artifacts)
// Compile output.value.source and output.value.files with Typst 0.15.1 or later.
```

### What the writer does with the result

- **Equation numbers.** A display formula with a `tag`, such as `(3)` for
  `\tag{3}`, is written as
  `#math.equation(block: true, numbering: _ => "(3)", $ … $)`. Typst shows the
  number at the right margin. The tag is always written as a string literal.
  An inline formula leaves its tag out and reports
  ``SemanticDiagnostic/Code/mathApproximated``.
- **Approximations.** When `isExact` is false, the writer reports
  ``SemanticDiagnostic/Code/mathApproximated`` with the notes and the byte
  range of the block.
- **Errors.** When the function throws, the writer reports
  ``SemanticDiagnostic/Code/mathConversionFailed`` with the error's
  description and uses the formula's artifact, or its TeX as code.
- **Macros.** Formulas are requested in the order they appear in the Typst
  output, footnotes included. Each request carries the macros returned for the
  formula before, so `\gdef` and `\newcommand` with `globalGroup` work across
  the document. Start values go in `TypstWriter(math:macros:preamble:)`.
  A footnote stands at its reference in the output, but its text may follow later
  definitions in the source. A host that knows the macros at each formula in
  source order, as the document compiler does, sets `TypstWriter.macroContexts`.
- **Fonts.** The preamble is put before `TypstDocument.prelude` in
  `TypstDocument.source`. `TypstFontPreset` sets the text, heading, code and
  math fonts. Only `computerModern` is built into Typst; the others need their
  fonts installed or passed to the compiler.

### Approximate or exact

With `policy: .approximate` the engine writes Typst math also when a formula
can only be approximated, and the writer reports it. Typst math is searchable
and matches the document's font. A host that prefers the exact KaTeX picture
passes `policy: .strict`: the engine then throws, and the writer falls back to
the formula's artifact. Render the artifacts for `document.artifactRequests`
as usual so that the fallback has a picture.

### Trust

The math function and the preamble are trusted host code. Their output is
inserted as Typst source without escaping. `TypstMathEngine` never copies code
from the TeX into its output, so untrusted Markdown stays untrusted text. Do
not pass a preamble that comes from the document.
