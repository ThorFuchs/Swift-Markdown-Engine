# DOCX and ODT

`DOCXWriter` writes a WordprocessingML package and `ODTWriter` an OpenDocument
text package. Both produce editable documents with named styles, so the result
can be restyled in Word, Pages or LibreOffice.

| Option | Default | Effect |
| --- | --- | --- |
| `paper` | `.a4` | `.a4` or `.letter` |
| `bodyFontSize` | 11 | 8 to 24 points; others throw `invalidOptions` |
| `headingPageBreak` | `false` | Starts every heading on a new page |

## Content

- Headings use the Heading 1–6 styles and carry bookmarks, so `#anchor` links
  work.
- Footnotes are native footnotes. A footnote referenced again shows its number.
  Footnotes can't nest: a footnote referenced from another footnote is
  appended to it.
- Lists are native numbered or bulleted lists and keep their start number.
  Task items start with ☒ or ☐.
- Tables keep their column alignment and repeat their header row.
- Alerts are paragraphs with a coloured border and a title.
- Math and diagrams are pictures when the host supplies them, otherwise their
  source in a code paragraph.

## Pictures

DOCX uses PNG and JPEG. When the host also supplies an SVG for the same
request, it is stored as well, so Word shows the vector picture and keeps the
raster one as a fallback. ODT uses PNG, JPEG or SVG. Pictures are scaled down
to the text width, or to the column width in tables, and inline formulas sit
on their baseline.
