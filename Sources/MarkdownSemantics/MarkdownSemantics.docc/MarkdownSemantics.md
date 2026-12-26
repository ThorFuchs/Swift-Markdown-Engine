# ``MarkdownSemantics``

Read Markdown once and keep what it means.

## Overview

A ``DocumentSnapshot`` is one immutable reading of a source: its blocks, formulas, diagrams, images, links and
footnotes, each with its place in the original bytes. The compiler and the live session both start from it, so they
can't disagree about a document.

Formulas and pictures become ``ArtifactJob`` values. An ``ArtifactProvider`` renders them, and a ``RenderKey`` tells
when an earlier result still fits.

## Topics

### Reading a source

- ``SourceText``
- ``DocumentRevision``
- ``SemanticOptions``
- ``DocumentSnapshot``
- ``FrontMatter``
- ``SnapshotError``

### Blocks and occurrences

- ``BlockDescriptor``
- ``BlockID``
- ``BlockKind``
- ``Occurrence``
- ``OccurrenceID``

### Rendering artwork

- ``ArtifactProvider``
- ``ArtifactPlan``
- ``ArtifactJob``
- ``RenderKey``
- ``RenderParameters``
- ``RenderedArtifact``
- ``ArtifactFailure``
- ``ArtifactConverter``
- ``MathContextProvider``

### Finding out what happened

- ``EngineDiagnostic``
- ``EngineCounters``
- ``SemanticTrace``
