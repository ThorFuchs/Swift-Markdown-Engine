# Rendering documents

Show Markdown with the native views.

## Overview

### From source

``MarkdownView`` owns a persistent preparation session for its SwiftUI identity. It prepares exact source bytes once per revision, outside the view body, and re-prepares the native layout when the style, colour scheme or width changes. The host owns the scroll container and outer padding. For long documents inside a host `ScrollView`, pass ``MarkdownLayoutMode/lazy``.

### From a prepared document

A host that already prepares its documents, such as an editor, passes the `PreparedMarkdownDocument` itself with `MarkdownView(document:)`. The view never parses it again. The revision derives from the content, so every view of identical input shares one semantic plan; only the width-specific layout is per view. The Markdown string initializer is the convenience path that prepares the source first.

A prepared document never shows a preparation phase: the view presents it in the update that learns its container width. Special content shows its readable source until its artwork arrives.

### One block at a time

`MarkdownView(block:in:)` renders one top-level block of a prepared document, so a host can split a long document into many views, for example rows of a `LazyVStack`. Each block view keeps the document's context (revision, endnote numbering, reference definitions), shares the document's semantic plan and prepares only its own block's layout and artwork.

### A block editor's stack of block views

A block editor such as View Markdown's Edit view shows one `MarkdownView(block:in:)` per top-level block in a host-owned stack and prepares the whole document again after every edit. Every edit therefore produces a new revision and new node identities, but most blocks did not change. The block views are built for that:

- **Stable rows.** Adopt each new revision in a `MarkdownDocumentModel` and use its rows, `ForEach(model.rows)`, as the stack's identity. Each row has a `MarkdownBlockID` that unchanged, moved and edited blocks keep across revisions. `PreparedBlock.id` belongs to one revision; a stack keyed by it would rebuild every row on every edit and keep nothing.
- **Kept blocks.** Each `PreparedBlock` has a `contentKey` that stays the same while the block's exact source bytes, prepared content and endnote context are unchanged, wherever the block moved. When a block view receives a new revision and its block's content key and all other inputs are unchanged, it keeps its presentation: no new layout, no artwork or code requests and no flash. Link activations from a kept block reach the authority with the current revision's occurrence. A block whose images changed, or that takes part in endnote navigation while a navigator is bound, is presented again.
- **Shared work.** The display projection, the semantic plan, the occurrence indexes, link and endnote bindings are made once per revision and shared by every view of it. Each block view has its own budgets: 32 artworks, 32 images, 32 code blocks and 128 inline attachments.
- **Artwork and code without flashing.** Artwork is cached process-wide by engine identity and exact request (kind, UTF-8 source, appearance, point size and ink), never by revision, and bound in the same update that presents a block. Highlighted code is cached per code block by engine, language and exact source. Identical concurrent requests share one render; an engine that answers ``RichArtifactError/busy`` is asked again and never recorded as failed.
- **Spacing.** With `edges: .documentFlow` a block view's top padding is the collapsed gap to the previous top-level block and it has no bottom edge, so the stack keeps the rhythm of one document view. `PreparedMarkdownDocument.gap(before:style:mode:adjustments:)` returns the same gap for hosts that pad rows themselves.
- **Height.** A prepared block lays out synchronously in the update that learns its width, so its first committed frame has its height. `onMarkdownBlockHeightChange(_:)` reports later changes, for example when a formula's artwork arrives.
- **Refusals.** A refused block view shows its own block's source (the host's `fallbackSource`, or the block's exact UTF-8 range), never the document. A document-level refusal, such as a refused style, is a compact placeholder over that source. `onMarkdownRefusal(_:)` reports the block and the reason.

```swift
ForEach(model.rows) { row in
    MarkdownView(block: row.block, in: model.document, style: style, artwork: provider, edges: .documentFlow)
}
.markdownCodeThemes(light: lightTheme, dark: darkTheme)
.onMarkdownRefusal { block, reason in log(block, reason) }
```

### Rich artwork, images and code

Rich artwork comes from a host-supplied ``NativeRichArtifactProvider``: pass it as `artwork:` to `MarkdownView(document:)` or `MarkdownView(block:in:)`, set it for a whole hierarchy with `markdownArtworkProvider(_:)`, or use ``NativeRichMarkdownView``. Artwork is drawn at the size and in the ink (foreground) of its role in the style, unless the host passes `mathPointSize:`. Code token colours can travel with the host's style as a `CodeTokenPalette`, applied with `markdownCodeThemes(light:dark:)` and ``NativeCodeTheme/init(palette:base:)``. Images draw only from bytes the host admitted in ``NativeImageResources``; code is highlighted only through explicit ``NativeCodeHighlightOptions``. Nothing is loaded or executed implicitly. Which typed sources count as special content (formulas, `math` and `mermaid` fences) is one explicit admission table, chosen with `markdownSpecialContentAdmission(_:)`; a fence no rule names stays a code block.

Artwork engines are registered in a ``MarkdownEngineCatalog`` and chosen with `markdownEngineCatalog(_:)`. A catalog holds factories, not engines: an engine starts once per process and identity when a document first contains one of its kinds, serves every document and view, and is released when no view uses it. Its results are shared across documents and views. Engines of different kinds run concurrently, so a slow diagram does not hold back a formula. An explicit ``NativeRichArtifactProvider`` takes precedence over the catalog.

A catalog can also hold one annotation engine, a `MarkdownAnnotationEngineRegistration` that highlights code. It starts only for a document with code, and one analysis per document is shared by all its views. An explicit ``NativeCodeHighlightOptions`` provider takes precedence. The optional adapters provide registrations: `swiftMathEngine` (formulas), `mermaidDiagrams` (Mermaid) and `swiftHighlight` (code).

The views prepare the native layout themselves. Measurement, placement and drawing are internal to the package and can change without affecting hosts.

### Links

Pass a ``NativeLinkAuthority`` to admit links. Admission is decided at preparation, once per revision; activation reaches only the authority, never the system. Refused and invalid destinations stay visible as inert text. A ``NativeDocumentNavigator`` receives in-document navigation requests, such as an endnote reference and its backlink.

### Text selection and search hits

`markdownTextSelection(_:)` turns on the system's text selection for the views below. A selection stays within one paragraph, heading, table cell or code block.

On macOS, `markdownSharedTextSelection(_:)` lets one selection run across blocks. Apply it to the view that holds the text that belongs together, for example a stack of block views. Copied text is plain; list markers, table cells and formula sources are kept.

To highlight search hits, search the texts the views show and pass the hits back as marks:

```swift
let hits = document.textContainers().flatMap { container in
    container.text.ranges(of: query).map { MarkdownTextMark($0, in: container) }
}

MarkdownView(document: document)
    .markdownTextSelection()
    .markdownTextMarks(MarkdownTextMarks(revision: document.revision, hits),
                       colors: .init(match: .yellow, current: .orange))
```

A hit can span bold, code and link runs, because a container's text covers the whole paragraph. Marks change only the background, so stepping through hits prepares nothing again. They belong to one revision: after an edit, search the new document. Counting hits and scrolling to one stay with the host; `MarkdownTextContainer.blockID` names the block for a ``NativeSemanticAnchor``.

### Layout model

Block spacing follows the donor's CSS box model: adjacent sibling spacing collapses to the larger value, the root edges belong to the host, and text lines occupy full line boxes. The rendering is not a pixel-identical copy of View Markdown.
