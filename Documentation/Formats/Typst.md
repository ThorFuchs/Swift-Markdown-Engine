# Typst

`TypstWriter` writes Typst markup. It does not compile it: the host passes
`TypstDocument.source` and `TypstDocument.files` to a Typst compiler such as
Swift-Typst and controls fonts, page setup and the compiler's limits.

`source` is the host's preamble, if any, then `TypstDocument.prelude`, then
the body. The prelude defines
the helpers the body uses (`md-alert`, `md-task`, `md-image`). A host with its
own template can use `body` with a prelude of its own that defines them.

`md-alert` and `md-task` take colors, box, text and size from the Typst state
`document-styles` when it has them. The theme module of DocumentStyles
(Swift-Styles 0.2 or newer) fills that state, in the light or the dark colors. Without a
theme the prelude's own values apply. Swift-Styles describes the entries in
`Docs/TypstElements.md`.

## Math

Typst does not read TeX. The writer uses, in this order:

1. the host's math function, trusted code that turns TeX into Typst math:
   `TypstWriter(math:macros:preamble:)` with a `MathRenderer`, or the simpler
   `TypstWriter(mathConverter:)`;
2. a picture artifact (SVG, PDF, PNG or JPEG), aligned on its baseline;
3. the TeX as code, with a `math-as-source` diagnostic.

A `MathRenderer` gets a `TypstMathRequest` per formula, in output order,
footnotes included, and returns `TypstMath`:

- `tag` numbers a display formula:
  `#math.equation(block: true, numbering: _ => "(3)", $ … $)`. The tag is
  always a string literal. Inline formulas leave it out and report
  `math-approximated`.
- `isExact: false` reports `math-approximated` with the `notes`.
- `macros` replace the macros the next formula is given, so definitions such
  as `\gdef` carry through the document. nil keeps them.
- When the function throws, `math-conversion-failed` reports the error and the
  formula falls back to steps 2 and 3.

The DocC article *Native Typst math with SwiftMathTypst* shows a host that
uses Swift-Math-Engine's `TypstMathEngine`.

## Labels

A heading's anchor becomes its label, so `#anchor` links and PDF outlines
work. `TypstDocument.headings` lists them. Footnotes referenced more than once
are written once and referred to by label. Footnotes can't nest: a footnote
referenced from another footnote is appended to it, and the reference shows its
number.

Text is escaped so that no Markdown text is read as Typst markup or code.
Pictures are stored as `assets/image-NNNN.ext` in `files`.
