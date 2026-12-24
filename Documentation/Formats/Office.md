# DOCX and ODT

`DOCXWriter` writes a WordprocessingML package and `ODTWriter` an OpenDocument
text package. Both produce editable documents with named styles, so the result
can be restyled in Word, Pages or LibreOffice.

| Option | Default | Effect |
| --- | --- | --- |
| `paper` | `.a4` | `.a4` or `.letter` |
| `bodyFontSize` | 11 | 8 to 24 points; others throw `invalidOptions` |
| `headingPageBreak` | `false` | Starts every heading on a new page |
| `pages` | `nil` | Pages with headers, footers, columns and backgrounds, instead of `paper` |

## Pages

`pages` takes the page parts of a document as markup. The writer puts them into the package and starts the
sections: a cover, the text before the first chapter and one for each heading of `chapterLevel`, if `chapter`
(DOCX) or `chapterMaster` (ODT) is set. Pictures and tables fit `columnWidth`. The writers don't know where the
parts come from, so they need no particular version of Swift-Styles. Its `DOCXPageProjector` and
`ODTPageProjector` write them from a page style, in releases after 0.2.1:

```swift
let parts = try DOCXPageProjector.parts(for: pageStyle, theme: theme, info: info)
func section(_ kind: DOCXPageParts.Section) -> DOCXPages.Section {
    .init(
        first: parts.sectionProperties(kind, isFirst: true),
        following: parts.sectionProperties(kind, isFirst: false))
}
let pages = DOCXPages(
    files: parts.files.map {
        .init(
            kind: $0.kind == .header ? .header : .footer, name: $0.name, relationshipID: $0.relationshipID,
            xml: $0.xml)
    },
    background: parts.background, settings: parts.settings,
    cover: .init(section: section(.cover), lines: [title, author], textColor: parts.coverTextColor),
    text: section(.text), chapter: parts.chaptersAreSections ? section(.chapter) : nil,
    chapterLevel: info.chapterLevel, columnWidth: parts.columnWidth)
let output = try DOCXWriter(options: DOCXOptions(pages: pages)).write(document, title: title)
```

`ODTPages` has the same names as `ODTPageParts`. Names that collide with the writer's own files or can't stand in
a package throw `invalidOptions`. The markup itself is not checked.

LibreOffice 24.2 reads the header of a chapter's first page from a DOCX file but can show the running header there.
In ODT it shows the right one. The files have not been opened in Word.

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
