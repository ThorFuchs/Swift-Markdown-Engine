# SwiftUIMDHighlight

0.2.0: `SwiftUIMDHighlight` is a portable product of the root package,
behind the `Highlighting` package trait (on by default); hosts add
`.product(name: "SwiftUIMDHighlight", package: "SwiftUI-MD")`. This
directory is its test and specimen harness. Swift tools 6.4; Swift-Highlight
1.1.0 or a later compatible release. The portable library has no SwiftUI,
WebKit, HTML renderer, code-card or execution dependency. Apple-hosted
native test/specimen targets additionally use SwiftUIMD.

```swift
import SwiftUIMDCore
import SwiftUIMDHighlight

let document = try MarkdownPreparer().prepare(source)
let display = PreparedDisplayDocument(document)
let analyzer = CodeHighlightPreparation()
let highlights = try await analyzer.prepare(display)
```

Use the same prepared code block and occurrence ID when looking up results.
Only explicit single-language fences are admitted; rich math/Mermaid
fences, ambiguous info strings, indented code and unsupported languages
remain literal. Analysis is whole-block; scope data contains no HTML or
appearance. There is no hard regex deadline.

Run `swift test --package-path Adapters/SwiftUIMDHighlight` from a fresh
exact checkout. Verify the Swift-Highlight and SwiftGFM dependency checkout
HEADs as well as Package.resolved. NR08B adds opt-in native rendering: pass the retained analyzer to
`MarkdownView(markdown:codeHighlighting:)` or `NativeRichMarkdownView` through
`NativeCodeHighlightOptions(provider: analyzer)`. The native path uses the
same provider-neutral carrier in SwiftUIMDCore, with immutable prepared
AttributedString values. Appearance/style changes reuse completed analysis.
Missing, refused or invalid results remain literal. Existing producer and
resource boundaries stay unchanged.

On macOS:
```sh
swift run --package-path Adapters/SwiftUIMDHighlight SwiftUIMDHighlightSpecimen
```

Combined NR08A/B qualification:
`/bin/bash Scripts/qualify-nr08ab-macbook.sh <exact commit>`.

