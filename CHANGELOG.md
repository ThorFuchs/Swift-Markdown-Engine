# Changelog

## 1.0.0-rc.5

The fifth candidate for 1.0. It reads front matter with Swift-YAML and corrects diagrams in EPUB, code in dark PDF
documents and formulas in footnotes.

### Added

- `TypstWriter.macroContexts`: the macros in effect at single formulas, for a host that knows them in source order.
- `FrontMatter.data` has every value of the front matter, nested ones too, as Swift-JSON `JSON`.
- An entry of the front matter that is not valid YAML gives the warning `front-matter-invalid` with its line. The other
  entries are still read. `FrontMatter.problems` has the same list.
- `FrontMatter.read(_:)` reads the front matter of a source without parsing the Markdown.

### Changed

- Swift-YAML reads the values of the front matter as YAML 1.2, in place of a small reader of the engine. Values over
  several lines, block text, `\u` escapes, comments after quotes and anchors are now right, and `author` can be a list of
  names with details. Needs Swift-YAML 1.1.
- Text between two `---` lines is no longer taken for front matter when a paragraph follows a blank line in it.
- `FrontMatter.detect(parserText:)` only finds the block and no longer returns fields.
- Reading a source with front matter in a cancelled task throws `SnapshotError.cancelled`.
- The package resolves Swift-Math-Engine 1.4.2, Swift-Chart-Graphics 0.10.0 and Swift-Composition-Graphics 0.12.0. The
  finished programs are built from these versions. Swift-Styles, the old name of Swift-Style-Engine, is no longer needed.

### Fixed

- EPUB publications with Mermaid or PlantUML diagrams pass EPUBCheck. The writer removes repeated ids from a drawing
  and replaces the paragraphs in Mermaid's labels, which look the same.
- Code in Typst and PDF documents with a dark theme can be read. Typst's own colors for words are made for white paper,
  so on a dark background words are plain now unless the theme has colors for them.
- In Typst and PDF documents a formula in a footnote sees the macros defined before the footnote's text, as in the other
  formats. It saw only those defined before the reference, and was written as TeX if one was missing.
- An arrow with a label, such as in `\ce{A ->[k] B}`, stands on the line in Word, with its label above. Comes from
  Swift-Math-Engine 1.4.2.

## 1.0.0-rc.4

The fourth candidate for 1.0. It brings `mdc` and the resolved versions up to the current releases of the engines.

### Added

- Chemical formulas with `\ce` and quantities with `\pu`, in the notation of mhchem, in every output. Typst, and so PDF,
  approximates the alignment of some scripts and says so with a `math-approximated` warning. Needs Swift-Math-Engine 1.4.
- A code block with the word `diagram` is a diagram. It holds a diagram document of Swift-Diagram-Engine: JSON with the
  data and how to show it. The reader, the block editor and every output treat it like Mermaid, with the style of the
  document. Drawing it needs the first version of Swift-Diagram-Engine with the language `diagram`. Before that, and on
  Linux, the source stays with a diagnostic, and strict publication refuses it like any diagram that isn't drawn.
- The block palette has "Chart", which starts with a small diagram document.

### Changed

- Swift-Math-Engine is required from 1.4.0.
- The package resolves Swift-Math-Engine 1.4.1, Swift-Diagram-Engine 0.15.0, Swift-Style-Engine 2.0.0, Swift-JSON 2.2.0
  and Swift-Liquid 4.2.1. The finished programs are built from these versions.
- `DocumentStyles` comes from Swift-Style-Engine 2.0, the new name of Swift-Styles. Imports and output stay the same. If
  another package still asks for Swift-Styles, that one has to be 1.3.0 or newer. Xcode needs to be 27 or newer while both
  names are in one project.

### Fixed

- Long arrows in Word equations are written as characters of their own. Comes from Swift-Math-Engine 1.4.1.

## 1.0.0-rc.3

The third candidate for 1.0. It carries the patterns and fonts of a style into the outputs.

### Added

- `CompilationRequest.supplement` brings the patterns and font files of a style, as a `ThemeSupplement` from Swift-Styles.
  HTML embeds the fonts, EPUB packs them, and Typst and PDF are typeset with them. What a target can't show, such as a
  pattern in Word, is a `theme-loss` warning. Without a supplement every output stays the same. Needs Swift-Styles 1.1.
- `EPUBOptions.files` adds files that the style sheet names, such as fonts.

### Changed

- Swift-Styles is required from 1.1.0.

## 1.0.0-rc.2

The second candidate for 1.0. It fixes what the first one showed wrongly and requires Swift-Styles 1.0.

### Added

- Scripts and a workflow that pack `mdc` for macOS and Linux, for people without Swift. The Linux programs are linked
  statically and run on any distribution. See [Finished programs](Docs/CLI-PROGRAMS.md).
- `RichArtifactRequest.mathDefinitions`: the earlier formulas of the document that define macros. Artwork providers of
  your own can read them before the formula.
- `PDFRasterConverter.pdfToTransparentPNG` for Word documents with a theme. `pdfToPNG` puts a white box on tinted paper.

### Changed

- Swift-Styles is required from 1.0.0. The `DocumentStyles` types in the API are stable now.
- Diagrams in a theme draw their edges in a color between ink and paper with a contrast of at least 3 to 1. They had
  the color of the theme's hairlines and were hard to see. A theme that styles `diagram.edge` keeps its color.
- The SwiftUI views show the title of a GitHub alert, such as "Note", instead of the `[!NOTE]` marker.
  `PreparedBlock` still has the marker in its content, and `MarkdownTextContainer.text` is what the view shows.

### Fixed

- In the SwiftUI views a macro defined with `\gdef`, `\xdef` or `\global` now reaches the formulas after it, as in the
  exported formats. Editing the definition draws those formulas again.
  A formula that only defines macros is no longer shown as its source.
- A document may define a macro with the name of a builtin command, such as `\v`. The definition was ignored for some
  commands. Needs Swift-Math-Engine 1.2.1.
- The labels of Mermaid edges stand on the paper of the theme, not on a white or black box.

## 1.0.0-rc.1

The first candidate for 1.0. Apps can test it; other packages stay on 0.5 until the final version. The API
follows semantic versioning from 1.0.0 on, except for the products that the README names under Stability.

### Added

- The command line has the short name `mdc`, and a contract that scripts can rely on: `--help` and `help <command>`,
  `--version`, `capabilities` as JSON, `completions` for bash, zsh and fish, `-` for standard input, `--` to end the
  options, `-o`, and `--diagnostics human|json`. The JSON of `capabilities` and `--diagnostics` has the shape that `jnc`
  of Swift-JSON uses. `check` reports what a strict build would refuse and writes nothing. The
  README lists the exit status.
- `SwiftMathOMMLConverter` writes Word equations from the TeX with the definitions in effect at their place, with Swift
  Math Engine's `OMMLEngine`. It says what Office Math cannot show, with the position in the source.
- `ArtifactConverter(from:to:identity:convertRendered:)` also gets the job, and returns an `ArtifactConversion` with its
  fidelity and notes. `ArtifactResolution.artifactStore(convertingTo:)` runs only the conversions a writer reads.
- `Publisher.unrelatedEntries(in:)` names the files in a directory that no build wrote.
- `markdownEngineVersion`.

### Changed

- The command line refuses unknown options and wrong values with exit status 2. It ignored them before. A file that
  cannot be read gives 7 instead of 1, a source that is not UTF-8 gives 5.
- `build` refuses a directory that holds other files, because a build replaces the whole directory. `--force` allows it.
- `StoredZIPArchive` is no longer public in `SwiftMD`. It was an alias of the type in Swift-ZIP, which is below 1.0;
  import `ZIPFormat` from there instead.
- Swift-Styles is accepted up to 2.0.0, so an app can move to Swift-Styles 1.0 with this package.
- The command line takes Word equations from `SwiftMathOMMLConverter`. A strict DOCX build now refuses a formula that
  Word cannot show completely, such as an array with rules. `MathMLToOMML` dropped the rules without a word.

### Fixed

- Writing a long document with many formulas took time that grew with the square of its length. 19,000 formulas and
  headings in 1,000 sections: 50 s before, 0.2 s now (debug build).
- An edit in the block editor that made the document too large to show left the session on the new text, and every edit
  after it failed. The edit is now refused as a whole.
- LibreOffice lost parts of the formulas in an ODT, or showed `¿`: the `=` that begins a line of `aligned`, signs such as
  `x^+`, accents such as `\hat{x}`, `|x|`, `[0,1)`, and whole formulas with `\bigl( … \bigr)`. `cases` got a second brace.

## 0.5.0

### Added

- `CompilationRequest.theme` styles the Typst and PDF targets as well, in the appearance of the request. The Typst
  project gets a `theme.typ` that `main.typ` applies. Without a theme both stay the same.
  `SwiftTypstPDFRenderer.renderer(fonts:)` takes font files for the PDF, such as those of the theme. A family that is
  missing there is replaced and reported as `pdf-warning`.

### Changed

- A host that sets `CompilationRequest.theme` and adds a theme module to the Typst output itself must drop its own.

### Known limits

- In dark mode the line above the footnotes of a Typst or PDF document needs Swift-Styles 0.6.1. It is black with an
  older version.

## 0.4.0

### Added

- `CompilationRequest.theme` also styles the LaTeX target. It writes `theme.sty` beside `document.tex` and uses its
  commands for inline code, alerts, task boxes, tables and figures, in the appearance of the request. The document
  then needs LuaLaTeX. Without a theme `document.tex` stays the same. `LaTeXWriter(elements: .themed)` and
  `LaTeXDocument.article(title:paper:preamble:)` do the same without the compiler.
- `CompilationRequest.theme` styles DOCX and ODT too, in the appearance of the request. Text, headings, quotes,
  alerts, code, lists, tables, footnotes and formulas use named styles that can be changed in Word or LibreOffice.
  Without a theme the files stay the same. `DOCXOptions.theme` and `ODTOptions.theme` do it without the compiler and
  go together with `pages`, which then sets the paper. Fonts are named, not embedded.
- Keywords, strings, numbers, comments and names in code follow the theme's roles `code.keyword` to `code.name` in
  HTML, EPUB, LaTeX, DOCX and ODT. The caller passes `SwiftHighlightTokenizer.tokenizer` of the new product
  `MarkdownEngineHighlight`, or a tokenizer of its own, as `CompilationRequest.codeTokenizer`. Without it, or with a
  theme that sets none of these roles, the files stay the same. `HTMLOptions`, `LaTeXWriter`, `DOCXWriter` and
  `ODTWriter` take it too. `CodeTokenPalette(_:mode:)` gives the same colors to the native views.
- `CompilationRequest.titleBlock` writes title, subtitle, author and date before the text, and
  `CompilationRequest.contents` a table of contents. HTML, Typst, PDF, LaTeX, DOCX and ODT have both; an e-book gets
  the title block and keeps its own navigation. A theme styles them with the roles `document.title` to
  `contents.chapter`. Without the two options the files stay the same. The CLI has `--title-block` and
  `--contents <levels>`, the writers take a `DocumentOpening`. A DOCX file has no page numbers in its contents until
  Word updates them, which it offers when it opens the file. LaTeX needs two runs.
- Front matter can have a `subtitle`.
- Comments in the source give a part of a document pages of its own: `<!-- page: landscape -->` for a wide table and
  `<!-- page: index -->` for an index in columns, both up to `<!-- page: end -->`. Each stands on a line of its own.
  Typst, PDF, LaTeX, DOCX, ODT and the print style of HTML turn the paper or set two columns, and no target shows the
  comments. A misspelled, misplaced or unclosed mark gives the diagnostic `page-mark`. `SemanticDocument.pageParts`
  lists the parts. Native views of a whole document leave the comments out, see `PreparedBlock.isPageMark`.
  `PagePart.isMark(_:)` helps hosts that read Markdown in their own way.
- The parts can have the pages of a page style from Swift-Styles 0.6: `TypstWriter.pageParts` and
  `LaTeXWriter.pageParts` call its functions and environments, `DOCXPages.parts` and `ODTPages.parts` take its
  sections and master pages. Pages without them keep such a part on the pages of the text and report it.

### Changed

- Swift-Styles is required from 0.5.0.

### Fixed

- The LaTeX target includes the pictures that `document.tex` refers to. They were missing from the output.

### Known limits

- DOCX files were checked with LibreOffice 24.2, not with Microsoft Word.
- In LaTeX, a table in an index can't break across pages.

## 0.3.0

### Added

- `DOCXOptions.pages` and `ODTOptions.pages` take the pages of a document: paper, margins, columns, headers,
  footers, backgrounds, a cover and chapters that start on a new page. The parts come from the caller, for example
  from `DOCXPageProjector` and `ODTPageProjector` in Swift-Styles. Without `pages` the files stay as they were.
- `CompilationRequest.theme` styles HTML pages and EPUB books with a DocumentStyles `ResolvedTheme`. An HTML page
  uses the appearance of the request; a book has light and dark, and the reading system picks one. Without a
  theme the output stays the same. Fonts are named in the CSS but not embedded. The other targets don't read it.
- A theme can style the parts of a diagram, such as nodes, edges and notes, with the roles `diagram.node` to
  `diagram.legend` of Swift-Styles 0.3. `DiagramDocumentStyle` passes them to Mermaid, PlantUML and Graphviz. A theme
  without these roles keeps its diagrams and their identity.
- Diagrams in exported documents can follow the theme too: `DiagramRuntimeProvider(runtime:documentStyle:)`.

### Changed

- Swift-Styles is required from 0.3.0 and Swift-Diagram-Engine from 0.8.0. `DocumentStyleRole` therefore has eight new
  cases for the parts of a diagram, and an exhaustive `switch` needs them.
- `MarkdownCompiler` now links `DocumentStyles`, which needs Foundation only.

### Known limits

- The DOCX and ODT pages were checked with LibreOffice 24.2, not with Microsoft Word or Pages. LibreOffice can show the
  running header and footer on the first page of a chapter in a DOCX file. In ODT that page is right.

## 0.2.0

### Added

- Alerts and task boxes in Typst follow a DocumentStyles theme, also in dark mode. `TypstDocument.prelude` reads
  the values from the Typst state `document-styles`, which newer Swift-Styles releases fill. Without them the
  pages look as before, except that a task box takes the color of the text around it instead of black.

### Changed

- `SwiftUIMDCore` uses the roles, properties and value names of DocumentStyles instead of its own copy.
  `SemanticStyleContract.DocumentStyleRole`, `DocumentStyleProperty`, `StyleFontWeight`, `StyleFontSlant`,
  `StyleAlignment`, `StyleMarkerPosition` and `StyleMarkerKind` are now type aliases of those types. Resolved
  styles, their JSON and what the snapshot admits stay the same. In code that reads the list directly:
  - `DocumentStyleRole.properties` is what a theme may set. What the native snapshot admits is the new
    `nativeProperties`; `propertiesWithoutNativeProjection` and `propertiesAdmittedNativelyOnly` name the
    differences.
  - `DocumentStyleRole.allCases` also has the figure caption and the five alerts, which the native renderer
    doesn't style yet. `nativeCatalog` has the previous 38 roles. An exhaustive `switch` needs the new cases.
  - `title` and `permitsSurface` are those of DocumentStyles: "Table" instead of "Table Container", for
    example, and no surface for footnotes.
  - A product that links `SwiftUIMDCore` or `MarkdownSession` now links `DocumentStyles` too, which needs
    Foundation only.
- Swift-Diagram-Engine, Swift-Styles, Swift-ZIP, Swift-Math-Engine (from 1.2.0) and Swift-Typst are accepted up to
  their next major version. Version 0.1.0 stopped at the next minor one, so an app could not use their newest
  releases with this package.

### Fixed

- An EPUB with light and dark diagrams shows the one for the reader's color scheme instead of both. A quote
  uses the full width of the page, as in the other formats.

## 0.1.0

The first release of Swift-Markdown-Engine. Its changes are relative to Swift-MD 3.1.0.

### Added

- `ODTWriter` embeds MathML artifacts as ODF formula objects (`Object<n>/content.xml`, media type
  `application/vnd.oasis.opendocument.formula`), which office suites lay out and keep editable. A formula
  with only a picture is still written as a picture. The TeX stays as the MathML annotation and the frame
  description.

### Changed

- `DocumentStyles` comes from Swift-Styles 0.1 instead of Swift-DocStudio 0.8. Both packages declare the module,
  so an app must drop Swift-DocStudio when it updates this package. The module name and its API are the same.
- Swift-Diagram-Engine is used from its releases, minor-compatible from 0.7.0, instead of a pinned revision.
  On Linux the `Diagrams` trait, which is on by default, now needs `pkg-config`, `libharfbuzz-dev` and
  `libfreetype-dev`. Without that trait nothing is added.
- `StoredZIPArchive` comes from Swift-ZIP 0.1 (`ZIPFormat`). `SwiftMD` keeps the name as a type alias, and
  EPUB, DOCX and ODT files keep the same bytes.

### Fixed

- `SwiftUIMD`: a list bullet sits beside the first line of its item. It was drawn at the top of the line.
- `SwiftUIMD`: text with bold, italic, code, links or formulas gets the theme's line spacing. It was laid out
  with the font's own spacing, tighter than plain text beside it.
- `SwiftUIMD`: a list nested in a tight list item follows the item's text without a paragraph gap, as in HTML.

The versions below are those of Swift-MD, before it moved into this package.

## 3.1.0

### Added

- Light and dark variants of a picture: `Artifact(appearance:)` takes an
  `ArtifactAppearance` (`.light` or `.dark`). When a store holds a dark
  variant, `HTMLWriter` writes both pictures, classed `appearance-light`
  and `appearance-dark`, so a page can switch with CSS and without
  rendering again. `HTMLPage.defaultStylesheet` follows
  `prefers-color-scheme`.
- `ArtifactStore.artifact(for:in:appearance:)` picks one variant.
- Typst: `TypstWriter.marksBlocks` marks where each top-level block and each
  footnote starts and ends with invisible `metadata` elements labelled
  `md-block` and `md-footnote`, so a host can locate them on the pages, such
  as to highlight the block being read aloud. The layout does not change.

### Changed

- `ArtifactStore.artifact(for:in:)` skips dark variants, so every other
  writer (Typst, DOCX, ODT, EPUB, LaTeX) keeps using the light picture.
  Stores without appearances behave as before.
- Typst: a rendered diagram or display formula is a `#figure` of kind
  `md-diagram` or `md-math` (unnumbered, not in the outline) instead of
  `#align(center, …)`, so a theme can give it spacing, a surface and a
  caption with `show figure.where(kind: …)`.

### Fixed

- Typst: a footnote's label follows the footnote directly, so no space
  appears between the note mark and the text after it, such as a period.

## 3.0.0

The only breaking change is the platform floor. The API is additive: code
that builds with 2.1.0 builds with 3.0.0 unchanged.

### Changed

- Swift-MD now requires macOS 15, iOS 18 and visionOS 2, like the other
  packages it is used with. Linux is supported as before.

### Added

- Native Typst math with equation numbers, approximation notes, error
  messages and macros shared across the document:
  `TypstWriter(math:macros:preamble:)` takes a `TypstWriter.MathRenderer`,
  which gets a `TypstMathRequest` per formula and returns `TypstMath`. Swift-MD
  gains no dependency; the DocC article *Native Typst math with
  SwiftMathTypst* connects Swift-Math-Engine's `TypstMathEngine`.
- A display formula with a tag is written as
  `#math.equation(block: true, numbering: _ => "(3)", $ … $)`.
- `TypstDocument.preamble`: trusted host rules, such as a math font, that
  `TypstDocument.source` puts before the prelude.
- Diagnostic codes `math-approximated` and `math-conversion-failed`.
  `TypstWriter(mathConverter:)` writes the same Typst as before; when the
  converter throws, it now also reports `math-conversion-failed` with the
  error.

## 2.1.0

### Added

- `HTMLRawPolicy.filter(HTMLRawFilter)`: raw HTML blocks and inline tags are
  passed to a host function, such as Swift-HTML's `HTMLSanitizer`, and its
  result is inserted as markup. Returning nil leaves the HTML out and reports
  `htmlOmitted`. Swift-MD gains no dependency.
- Note: code that switches exhaustively over `HTMLRawPolicy` needs a case for
  `.filter`.

## 2.0.0

Swift-MD is now one package of format writers built on one semantic document.
It no longer renders math or diagrams and no longer runs JavaScript: the host
renders them, for example with Swift-KaTeX and Swift-Mermaid, and passes the
results as artifacts. The package depends only on Swift-GFM 1.3.0.

### Added

- `SemanticDocument`, a projection of the Swift-GFM syntax tree with headings
  and anchors, alerts, task items, footnotes, math, diagrams and source byte
  ranges.
- `ArtifactRequest`, `Artifact` and `ArtifactStore` for formulas, diagrams and
  images the host supplies.
- `SemanticDiagnostic` and `WriterOutput`: writers degrade readably and report
  each fallback instead of failing.
- New writers: `HTMLWriter` (fragments, and pages as HTML, Web Archive, MHTML
  or WARC), `LaTeXWriter`, `PlainTextWriter` and `SemanticXMLWriter`.
- Rebuilt writers on the semantic document: `EPUBWriter`, `TypstWriter`,
  `DOCXWriter` and `ODTWriter`. They now write footnotes, task lists, alerts,
  internal links and pictures.

### Removed

- `MarkdownCompiler` and the HTML-only 1.x core.
- The adapter mirror (Swift-MD-Adapters): `SwiftMDBundled`,
  `SwiftMDIntegrated`, the KaTeX and Pele adapters, the Node workers and the
  command-line tool.
- The 1.x exporters and their models: `DOCXExporter`, `DOCXStyle`,
  `ODTExporter`, `TypstASTExporter`, `EPUBExporter`, `PublicationCompiler`,
  `WebPageExport`, `ExportTextOutput` and `ExportPackageZIP`.

### Migrating from 1.x

| 1.x | 2.0 |
| --- | --- |
| `MarkdownCompiler().render(markdown).html` | `HTMLWriter().body(SemanticDocument(markdown: markdown)).value.html` |
| `SwiftMDIntegrated.render(...)` | Render `document.artifactRequests` in the host, then use `HTMLWriter` |
| `DOCXExporter().render(markdown, style:)` | `DOCXWriter(options:).write(document, title:artifacts:)` |
| `ODTExporter().render(markdown, ...)` | `ODTWriter(options:).write(document, title:artifacts:)` |
| `TypstASTExporter(trustedMathRenderer:)` | `TypstWriter(mathConverter:)`; heading labels are the heading anchors |
| `EPUBExporter`, `PublicationCompiler` | `EPUBWriter(options:).write(document, metadata:artifacts:)` |
| `WebPageExport` | `HTMLWriter().page(document, ..., container:)` |
| `ExportTextOutput` | `LineEndings` and `LaTeXDocument.article(title:paper:)` in `SwiftMDText` |
| `ExportPackageZIP` | `StoredZIPArchive.encode(_:)` |
| `MarkdownEngine.render(as: .latex / .plainText / .xml)` | `LaTeXWriter`, `PlainTextWriter`, `SemanticXMLWriter` |

Highlighting is a closure, `HTMLOptions.codeHighlighter`, so the host can use
Swift-Highlight without Swift-MD depending on it.

## 1.1.0

SwiftGFM 1.1.0 supplies opt-in Markdown mathematics. Set `recognizeMath: true`
on an integrated renderer, or pass `--markdown-math` to the CLI, with KaTeX
configured. Existing calls keep their original behavior: dollar-delimited text
remains ordinary Markdown and configured `math` fences still render. Parser
limitations and diagnostics are described in the integrated rendering guide.

## 1.0.1

The experimental `SwiftMDDOCX` adapter projects the SwiftGFM AST to editable
WordprocessingML; it is distributed in the generated adapter package. Word
compatibility mode is explicitly configured. The Core runtime was unchanged.

## 1.0.0

The SwiftMD Core API retains byte-identical SwiftGFM rendering for the same
configuration and keeps optional renderer dependencies outside the root package.
The generated adapter distribution adds a single-call `SwiftMDBundled` API:
Swift highlighting, KaTeX block MathML and Pele diagram SVG. Apple uses
JavaScriptCore; Linux requires a trusted local Node executable. Precomputed
MathML and SVG do not require browser-side JavaScript.

This version documents its API, platform and security contracts and supplies
reproducible source/notice and independent scanner checks. Inline and `$$` math,
general sanitization, hard in-process resource limits and complete GFM
conformance are outside the contract. The adapter mirror is generated from the
reviewed SwiftMD source commit and retains the renderer and license notices.

## 0.1.0

Initial release of the SwiftMD core library. With the same configuration it
returns byte-identical SwiftGFM HTML. The root SwiftPM product depends on the
public SwiftGFM 1.0.1 release and does not require Node or a browser.

The source checkout also contains experimental block adapters and a CLI for
Swift-Highlight, KaTeX MathML and Pele SVG. These are not yet published as a
separate SwiftPM adapter mirror or CLI archive. The output can display its
precomputed MathML and SVG without client-side JavaScript. See the README,
extension guide and security documentation for trust and platform boundaries.

Inline and `$$` mathematics are not implemented. The published GFM corpus has
known differences from the pinned cmark backend; full conformance is not claimed.
