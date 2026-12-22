# ``SwiftUIMDCore``

Portable, immutable preparation of GitHub Flavored Markdown documents for native rendering.

## Overview

SwiftUIMDCore turns Markdown source into revision-scoped, immutable values that a native renderer projects without parsing again. SwiftGFM owns the Markdown semantics; this module adds the prepared document model, the semantic style contract and the inputs of host-supplied providers. It has no UI dependency and runs on Linux and Apple platforms.

```swift
import SwiftUIMDCore

let document = try MarkdownPreparer().prepare("# Hello\n\n**Native** Markdown.")
for block in document.blocks {
    print(block.id)
}
```

Preparation never fetches resources, executes code or opens links. Unsupported content stays visible, and the source is conserved.

## Topics

### Essentials

- <doc:PreparingDocuments>
- ``MarkdownPreparer``
- ``PreparedMarkdownDocument``
- ``PreparedDisplayDocument``
- ``MarkdownPreparationCache``

### Block identity

- ``BlockContentKey``

### Shown text and marks

- ``MarkdownTextContainer``
- ``MarkdownTextMark``
- ``MarkdownTextMarks``

### Semantic style

- ``SemanticStyleSnapshot``
- ``SemanticStyleSelection``
- ``SemanticStyleContract``

### Special content

- ``SpecialContentKind``
- ``SpecialContentPlacement``
- ``SpecialContentAdmission``
- ``SpecialContentAdmissionError``

### Provider inputs

- ``CodeHighlightProvider``
- ``MarkdownAnnotationEngineRegistration``
- ``RichArtifactRequest``
- ``MarkdownImageResourceKey``

### Accessibility

- ``SemanticAccessibilityStrings``
