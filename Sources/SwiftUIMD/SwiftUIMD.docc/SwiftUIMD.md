# ``SwiftUIMD``

Native, read-only SwiftUI rendering of GitHub Flavored Markdown documents.

## Overview

SwiftUIMD draws prepared Markdown documents with native SwiftUI text and layout: no WebView, no HTML DOM and no editor state. The semantic style follows the View Markdown resolved theme; without an explicit style the embedded canonical default is used.

```swift
import SwiftUIMD

struct ReaderView: View {
    let source: String

    var body: some View {
        ScrollView {
            MarkdownView(markdown: source)
                .padding()
        }
    }
}
```

The renderer never opens a URL, fetches a resource or executes code. Links become activatable only through a host-supplied ``NativeLinkAuthority``; without one they stay inert.

## Topics

### Essentials

- <doc:RenderingDocuments>
- ``MarkdownView``
- ``MarkdownLayoutMode``
- ``MarkdownBlockEdges``

- ``NativeRichMarkdownView``

### Selection and search hits

See <doc:RenderingDocuments#Text-selection-and-search-hits>.

- ``MarkdownTextMarkColors``

### Special content engines

- ``MarkdownEngineCatalog``
- ``MarkdownArtworkEngineRegistration``
- ``MarkdownEngineCatalogError``

### Links and navigation

- ``NativeLinkAuthority``
- ``NativeDocumentNavigator``
- ``NativeSemanticNavigationRequest``

### Resources

- ``NativeImageResources``
- ``NativeRasterImage``
- ``NativeRichArtifactProvider``
- ``NativeRichPDF``
- ``NativeCodeHighlightOptions``
- ``NativeCodeTheme``
