<!-- swift-banner:start -->
<h1 align="center" id="swift-markdown-engine">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Identity/compact/dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="Docs/Identity/compact/light.svg">
    <img alt="Swift Markdown Engine" src="Docs/Identity/compact/light.png" width="100%">
  </picture>
</h1>
<!-- swift-banner:end -->

[![CI](https://github.com/ThorFuchs/Swift-Markdown-Engine/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-Markdown-Engine/actions/workflows/ci.yml)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://www.swift.org)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

A shared Markdown compiler for command-line builds, native readers and block editors. It writes HTML, EPUB, PDF, Typst, LaTeX, Word and OpenDocument from one parse, and the same semantic model drives SwiftUI views and a block editor.

The package continues [Swift-MD](https://github.com/ThorFuchs/Swift-MD) and [SwiftUI-MD](https://github.com/ThorFuchs/SwiftUI-MD) under their module names. One semantic snapshot serves both execution paths: `MarkdownCompiler` for complete, reproducible builds, and `MarkdownSession` for readers and block editors.

## Command line

The tool is called `mdc`; `swift-markdown` is its long name.

```sh
swift run mdc build Examples/Pilot.md -o /tmp/pilot            # missing pictures fall back to their source
swift run mdc build Examples/Pilot.md -o /tmp/pilot --strict   # writes nothing unless everything is exact
swift run mdc check Examples/Pilot.md --diagnostics json       # what a strict build would refuse
swift run mdc build Examples/Qualification.md -o /tmp/doc --target html,pdf,epub,typst,docx,odt,latex --paper a4
swift run mdc help build
Scripts/qualify-compiler.sh /tmp/qualification                 # every target, checked by independent readers
```

`-` reads standard input. `mdc completions bash|zsh|fish` prints completions, and `mdc capabilities` describes every
command, option and exit status as JSON. With `--diagnostics json` every message is one line of JSON on standard error
with at least `kind`, `version` and `code`; an error that stops the run also has its exit `status`. Both
formats follow the ones of `jnc` from [Swift-JSON](https://github.com/ThorFuchs/Swift-JSON).

| Exit status | Meaning |
|---|---|
| 0 | Done |
| 1 | `check` found problems |
| 2 | Wrong call |
| 3 | A strict build was refused, nothing was written |
| 4 | The PDF could not be typeset, nothing was written |
| 5 | The source is not a readable document |
| 6 | A limit was reached, nothing was written |
| 7 | A file could not be read or written |
| 70 | Internal error |
| 130 | Cancelled |

## Stability

From 1.0.0 on the package follows [semantic versioning](https://semver.org): the public API, the commands and options of
`mdc`, its exit status and its JSON formats break only with a new major version. New members and new JSON fields can come
with any version.

Two products are excepted, because their API shows types of
[Swift-Diagram-Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine), which is below 1.0:

- `MarkdownEngineDiagrams`
- `SwiftUIMDDiagrams`

They can change with a minor version until Swift-Diagram-Engine reaches 1.0.

Candidates such as `1.0.0-rc.5` are prereleases. The `DocumentStyles` types that `MarkdownCompiler`, `SwiftUIMDCore` and
`SwiftUIMDDocumentStyles` show come from [Swift-Style-Engine](https://github.com/ThorFuchs/Swift-Style-Engine), which follows semantic
versioning.

## Documentation

**[thorfuchs.github.io/Swift-Markdown-Engine](https://thorfuchs.github.io/Swift-Markdown-Engine/)** shows every format,
the syntax, the themes, whole example documents and the API reference of every module.

- [Architecture](Docs/Architecture.md)
- [Finished programs](Docs/CLI-PROGRAMS.md) of `mdc` for macOS and Linux
- [Three small programs to start from](Examples/QuickStart/Sources)
- [Documentation site: preview, checks and publishing](Docs/DOCS-SITE.md)
- [Contributor brief and first runnable example](AGENTS.md)
- [Markdown pilot input](Examples/Pilot.md)
- [As built: target graph, interfaces, measured counts and open boundaries](Docs/AS-BUILT.md)
