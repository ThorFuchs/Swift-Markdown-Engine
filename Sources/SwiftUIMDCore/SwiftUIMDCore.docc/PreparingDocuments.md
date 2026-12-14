# Preparing documents

Prepare Markdown once, outside view bodies, and reuse the immutable result.

## Overview

``MarkdownPreparer`` parses source with SwiftGFM and returns a ``PreparedMarkdownDocument``: the conserved source, the parser profile and the prepared blocks with revision-scoped identities. ``PreparedDisplayDocument`` wraps it as the revision-scoped input that renderers and providers such as code highlighting read.

For repeated requests, ``MarkdownPreparationCache`` keys preparation by exact source bytes, parser profile and math recognition, so identical requests share one parse.

### Choose a style

A ``SemanticStyleSnapshot`` is a validated resolved theme. ``SemanticStyleSnapshot/canonicalDefault()`` is the embedded, donor-verified default. ``SemanticStyleSelection`` picks a colour mode and reader adjustments; only the `markdownV2` profile is admitted.

### Rendering

The native views in `SwiftUIMD` build their composition plan, measurement and drawing from these values internally. Those plans are package-internal: they can change without breaking hosts, and no host needs to derive style or reparse blocks.

### Revisions

Every prepared value belongs to one revision. A changed source, style, colour mode or width produces a new preparation; values of another revision are refused, never rebound.

### Blocks across revisions

A block editor prepares the whole document again after every edit, so every revision and every ``PreparedNodeID`` changes. ``PreparedBlock/contentKey`` stays the same for a block whose exact source bytes, prepared content and endnote context did not change, wherever it moved. Hosts and the native views use it to keep a block's layout and artwork across revisions. ``PreparedBlock/utf8Range`` gives the block's exact UTF-8 bytes in the source and ``PreparedMarkdownDocument/source(of:)`` slices them; formulas carry their own ``PreparedFormula/utf8Range``. A top-level block quote that Swift-GFM recognizes as a GitHub alert carries its ``PreparedBlock/alert`` kind.
