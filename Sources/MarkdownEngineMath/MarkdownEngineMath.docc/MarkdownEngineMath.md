# ``MarkdownEngineMath``

Set formulas with Swift Math Engine.

## Overview

The adapters turn TeX into what each format reads natively: MathML for HTML and EPUB, Office Math for Word, and Typst
math for Typst and PDF. Macros apply in the order of the source. The module needs the package trait `Math`, which is
on by default.

## Topics

### Adapters

- ``SwiftMathMLProvider``
- ``SwiftMathTypstRenderer``
- ``SwiftMathOMMLConverter``
- ``MathMLToOMML``
