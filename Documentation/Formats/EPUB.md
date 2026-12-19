# EPUB

`EPUBWriter` writes an EPUB 3 package with one content document, built with
`HTMLWriter`, and a navigation document from the headings. The output passes
epubcheck without warnings.

`EPUBMetadata` holds the title, a BCP 47 language tag, an identifier, the
modification date and an optional author. Invalid metadata throws
`EPUBError.invalidMetadata`.

| Option | Default | Effect |
| --- | --- | --- |
| `html` | `HTMLOptions()` | Options for the content; resources are always package files |
| `stylesheet` | `EPUBWriter.defaultStylesheet` | The CSS stored as `EPUB/style.css` |
| `includesSource` | `false` | Stores the Markdown as `EPUB/source.md`, linked from the package metadata |

Content with MathML is marked with the `mathml` property. Pictures are stored
under `EPUB/images/`.
