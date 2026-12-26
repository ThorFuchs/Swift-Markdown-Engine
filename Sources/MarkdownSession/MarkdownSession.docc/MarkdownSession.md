# ``MarkdownSession``

Keep a document live while it is edited or streamed in.

## Overview

``MarkdownSession`` is an actor that owns the current revision. After an edit it reports a ``BlockDelta``: which blocks
are new, changed, moved or unchanged. A view then updates only those. Renderers can take their time, because a
result for text that has changed since is refused.

A stream is a transaction: the last confirmed revision stays available until the new input is complete.

## Topics

### The session

- ``MarkdownSession``
- ``SessionError``
- ``StreamUpdates``

### Edits

- ``SourceEdit``
- ``StructuralEdit``
- ``BlockDelta``

### Rendering what is visible

- ``LazyBlockPlan``
- ``RenderTicket``
- ``DeliveryOutcome``

### Native views

- ``NativePreparation``
- ``NativeBlock``
