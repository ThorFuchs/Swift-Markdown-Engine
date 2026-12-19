# LaTeX, plain text and XML

The `SwiftMDText` product holds three writers.

## LaTeX

`LaTeXWriter` writes a document body and the pictures it uses.
`LaTeXDocument.article(title:paper:)` wraps the body in a complete article
that compiles with XeLaTeX or LuaLaTeX, and with pdfLaTeX for Latin text
only: pdfLaTeX stops at characters its fonts lack. `LaTeXDocument.packages`
lists the packages the body needs, for hosts with their own preamble.

Math is passed through as TeX only when every command is on an allowlist of
math commands from LaTeX, amsmath and amssymb, every environment is a matrix,
`cases`, `array` or an amsmath alignment, and the braces balance. Other math
becomes a picture artifact (PDF, PNG or JPEG) or verbatim source with a
`math-as-source` diagnostic. Compile the output without shell escape.

LaTeX allows only a few levels of lists and quotes. Deeper lists are written
as numbered or dashed paragraphs, and tables inside lists or quotes use
`tabular` instead of `longtable`. Footnotes can't nest: a footnote referenced
from another footnote is appended to it.

## Plain text

`PlainTextWriter` writes readable text: underlined headings, `>` quotes,
indented code, list markers, aligned tables, `label <url>` links and numbered
footnotes at the end. Raw HTML is written as text, without a diagnostic.
`width` wraps paragraphs (0 keeps them on one line), and
`lineEndings` chooses LF or CRLF.

## XML

`SemanticXMLWriter` writes the semantic document as XML in the
`urn:swift-md:semantic-document:2` namespace, with source byte ranges as
`source-start` and `source-end` attributes. It is meant for inspection and for
tools that want the structure without a Markdown parser.
