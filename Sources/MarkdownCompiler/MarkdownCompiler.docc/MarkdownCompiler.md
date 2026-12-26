# ``MarkdownCompiler``

Turn one source into finished files.

## Overview

A ``CompilationRequest`` holds the source, the providers, the theme and the page setup. ``Compiler`` renders each
formula and picture once for all targets, and ``Publisher`` writes the files. A directory appears complete or not at
all. With `PublicationPolicy.strict` a formula or picture that is missing or inexact stops the build before
anything is written.

The command line `mdc` is a thin layer over this module.

## Topics

### Building

- ``CompilationRequest``
- ``Compiler``
- ``FrozenBuild``
- ``OutputTarget``
- ``PageSetup``

### Publishing

- ``Publisher``
- ``BuildOutput``
- ``OutputFile``
- ``PublicationError``

### Images and PDF

- ``LocalMedia``
- ``PDFRenderer``
- ``PDFRendering``
- ``PDFRenderingError``
