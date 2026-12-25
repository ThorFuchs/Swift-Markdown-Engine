# ``MarkdownArtifacts``

Collect the rendered formulas, diagrams and images of a document.

## Overview

``ArtifactResolver`` renders everything a snapshot needs, once per key, and binds each result to its place. The writers
of the package then read an ordinary artifact store. Use this module without the compiler when a host has its own
export pipeline.

## Topics

### Resolving

- ``ArtifactResolver``
- ``ArtifactResolution``
- ``MediaCatalog``

### Limits and policy

- ``PublicationPolicy``
- ``ResourceBudget``
