# Formats

Each writer reads a `SemanticDocument` and an `ArtifactStore` and returns a
`WriterOutput` with its value and diagnostics.

| Format | Product | Writer | Pages |
| --- | --- | --- | --- |
| HTML, Web Archive, MHTML, WARC | `SwiftMDHTML` | `HTMLWriter` | [HTML](HTML.md) |
| EPUB 3 | `SwiftMDEPUB` | `EPUBWriter` | [EPUB](EPUB.md) |
| Typst source, and PDF through a Typst compiler | `SwiftMDTypst` | `TypstWriter` | [Typst](Typst.md) |
| DOCX | `SwiftMDDOCX` | `DOCXWriter` | [Office](Office.md) |
| ODT | `SwiftMDODT` | `ODTWriter` | [Office](Office.md) |
| LaTeX, plain text, XML | `SwiftMDText` | `LaTeXWriter`, `PlainTextWriter`, `SemanticXMLWriter` | [Text](Text.md) |
| PDF pages and bitmaps | `SwiftMDExport` | `PDFOutputWriter`, `PDFPageRasterizer` | [Export](Export.md) |

## Shared rules

- **Artifacts.** `SemanticDocument.artifactRequests` lists every formula,
  diagram and image the document uses, once each, in document order. The host
  renders or loads what it can and adds the results to an `ArtifactStore`.
  Each writer takes the first format it supports from the artifacts given for a
  request.
- **Fallbacks.** A request with no usable artifact is written readably and
  reported with a `fallback` diagnostic: `math-as-source`, `diagram-as-source`
  or `image-as-text`. Raw HTML is written as text (`html-as-text`) or left out
  (`html-omitted`, HTML only). Plain text writes it as text and XML as an
  `html` element, without a diagnostic.
- **Links.** Only `http`, `https` and `mailto` links, and `#anchor` links to a
  heading in the document, stay active. Other links keep their label and show
  the destination as text (`link-as-text`).
- **Text.** Characters a format cannot hold are replaced with U+FFFD and
  reported as `invalid-character`.
- **Errors.** Writers throw only for invalid options, nesting deeper than 64
  levels, or output over a size limit. Packages are limited to 64 MiB, HTML
  pages and archives to 256 MiB.
- **Pictures.** Pictures with the same bytes share one file in a package.
  A raster artifact without a size is placed at 0.75 pt per pixel.
