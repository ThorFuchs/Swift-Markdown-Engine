# HTML

`HTMLWriter` writes polyglot XHTML: markup that is both valid HTML and
well-formed XML. EPUB reuses it.

## Fragments

`body(_:artifacts:)` returns an `HTMLBody` with the HTML of each top-level
block, its source byte range, the footnote section and the resources the
fragment refers to. A host can use the ranges to map a rendered block back to
the Markdown.

The markup follows GitHub where GitHub has a convention: alert classes
(`markdown-alert markdown-alert-note`), task lists (`contains-task-list`,
`task-list-item`), `language-x` classes on code, and footnote links
(`#fn:1`, `#fnref:1`). Headings carry their anchor as `id`.

## Options

| Option | Default | Effect |
| --- | --- | --- |
| `rawHTML` | `.escape` | `.escape` writes raw HTML as code; `.omit` leaves it out |
| `resourceLinking` | `.files(prefix: "assets/")` | `.embedded` writes data URLs; `.files` refers to files the host stores from `HTMLBody.resources` |
| `mathFormats` | `.svg, .mathML, .png, .jpeg` | The artifact formats used for math, in order of preference |
| `codeHighlighter` | none | A trusted closure that returns highlighted HTML for a code block |

MathML artifacts and the output of `codeHighlighter` are inserted as they are,
so both must come from trusted code. Raw HTML from the Markdown is never
inserted.

## Pages

`page(_:title:language:stylesheet:artifacts:container:date:)` returns a whole
page in one of four containers:

| Container | Output |
| --- | --- |
| `.html` | One file; pictures are data URLs |
| `.webArchive` | A binary property list that Safari and WebKit open |
| `.mhtml` | A `multipart/related` message |
| `.warc` | A WARC 1.1 file with a `warcinfo` record |

Archives store the page and its pictures under `HTMLWriter.archiveOrigin`
(`https://document.invalid/`). `HTMLWriter.defaultStylesheet` is a small
stylesheet that hosts can replace.
