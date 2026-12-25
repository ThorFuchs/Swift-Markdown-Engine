# ``SwiftUIMDEditorCore``

The state and the rules of a block editor, without a user interface.

## Overview

``MarkdownBlockEditorModel`` knows which block has the focus, what the keys do and how an edit in a block becomes an edit
of the source. Editors on any platform can use it. SwiftUIMDEditor is the SwiftUI view for it.

## Topics

### The model

- ``MarkdownBlockEditorModel``
- ``BlockEditorMode``
- ``MarkdownBlockEditorError``

### Backends

- ``MarkdownBlockEditorBackend``
- ``MarkdownStructuralEditorBackend``
- ``MarkdownPreparerBackend``
- ``MarkdownBlockEditorRevision``

### Keys and movement

- ``BlockKeymap``
- ``BlockEditorKey``
- ``BlockEditorCommand``
- ``BlockNavigator``
- ``BlockNavigationPolicy``

### Inserting and zooming

- ``BlockPalette``
- ``BlockTemplate``
- ``BlockZoom``
