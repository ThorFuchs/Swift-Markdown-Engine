# ``SwiftMD``

Turn Markdown into a semantic document that format writers can read.

## Overview

SwiftMD parses Markdown with Swift-GFM and projects the syntax tree into a
``SemanticDocument``: blocks, inlines and footnotes in a form that every output
format can read the same way. The writer products of the package — HTML, EPUB,
Typst, DOCX, ODT, LaTeX, plain text and XML — all start from it.

```swift
import SwiftMD

let document = try SemanticDocument(markdown: "# Hello\n\nInline $x^2$.\n")
print(document.headings.map(\.text))   // ["Hello"]
print(document.artifactRequests)       // [.math(tex: "x^2", display: false)]
```

Formulas, diagrams and images are not rendered here. The document lists them
as ``ArtifactRequest`` values; the host renders or loads them and passes the
results to a writer in an ``ArtifactStore``.

## Topics

### Guides

- <doc:GettingStarted>
- <doc:Security>
- <doc:TypstMath>

### Document

- ``SemanticDocument``
- ``SemanticBlock``
- ``SemanticBlockContent``
- ``SemanticInline``
- ``SemanticListMarker``
- ``SemanticListItem``
- ``SemanticTableRow``
- ``SemanticFootnote``
- ``SemanticHeading``
- ``PagePart``
- ``PagePartCommands``
- ``SemanticProjectionError``

### Artifacts

- ``ArtifactRequest``
- ``Artifact``
- ``ArtifactSize``
- ``ArtifactStore``
- ``CodeRun``
- ``CodeTokenizer``

### Writer support

- ``WriterOutput``
- ``SemanticDiagnostic``
- ``StoredZIPArchive``
