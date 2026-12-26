# Getting started

Parse Markdown, supply rendered artifacts and write a format.

## Add the package

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Markdown-Engine.git", from: "0.5.0")
```

Add `SwiftMD` and the writer products you need, such as `SwiftMDHTML`, to your
target.

## Parse

``SemanticDocument/init(markdown:profile:options:)`` parses with Swift-GFM's
`viewMarkdownV1` profile by default: GFM, footnotes, source positions and math
with per-formula recovery. To use another profile, or a document you parsed
already, use ``SemanticDocument/init(_:options:)``.

``SemanticDocument/Options`` chooses which fence languages are math (`math`)
and which are diagrams (`mermaid`), and how deep the tree may nest.

## Supply artifacts

``SemanticDocument/artifactRequests`` lists each formula, diagram and image
once. Render or load what you can and add it to an ``ArtifactStore``:

```swift
var artifacts = ArtifactStore()
for request in document.artifactRequests {
    if case .math(let tex, let display) = request {
        let svg = try renderFormula(tex, display: display)  // the host's renderer
        artifacts.add(Artifact(data: svg, format: .svg, size: svgSize, baseline: svgBaseline),
                      for: request)
    }
}
```

An ``Artifact`` can carry its size in points and, for inline formulas, the
distance from its bottom edge to the text baseline. A request may have several
artifacts in different formats; each writer picks the first one it supports.

## Write

```swift
import SwiftMDHTML

let output = try HTMLWriter().page(document, title: "Notes", artifacts: artifacts)
try output.value.write(to: url)
for diagnostic in output.diagnostics {
    print(diagnostic.code.rawValue, diagnostic.fallback?.rawValue ?? "", diagnostic.message)
}
```

Missing artifacts never stop a writer. The formula, diagram or image is
written as source or text and reported in ``WriterOutput/diagnostics``.
