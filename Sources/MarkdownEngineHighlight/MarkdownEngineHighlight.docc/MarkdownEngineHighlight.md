# ``MarkdownEngineHighlight``

Color the words of code in exported documents.

## Overview

Pass ``SwiftHighlightTokenizer/tokenizer`` as `codeTokenizer` of a compilation request. Keywords, strings, numbers,
comments and names then take the colors of the theme in HTML, EPUB, LaTeX, Word and OpenDocument. The module needs the
package trait `Highlighting`, which is on by default.

## Topics

### Finding words

- ``SwiftHighlightTokenizer``
