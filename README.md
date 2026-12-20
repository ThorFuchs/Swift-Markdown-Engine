# Swift Markdown Engine

A shared Markdown compiler for command-line builds, native readers and block editors. The first implementation will bring the semantic writers and the native presentation layer into one Swift package.

The package brings the Swift-MD writers and the SwiftUI-MD presentation layer together under their existing module names, and adds one semantic snapshot for both execution paths: `MarkdownCompiler` with the `swift-markdown` CLI for complete, reproducible builds, and `MarkdownSession` for readers and block editors. The migration is in progress; [Swift-MD](https://github.com/ThorFuchs/Swift-MD) and [SwiftUI-MD](https://github.com/ThorFuchs/SwiftUI-MD) stay the released packages until consumers qualify this one.

```sh
swift run swift-markdown build Examples/Pilot.md --out /tmp/pilot   # preview: missing artwork falls back to source
swift run swift-markdown build Examples/Pilot.md --out /tmp/pilot --strict
swift run swift-markdown trace Examples/Pilot.md
swift run swift-markdown build Examples/Qualification.md --out /tmp/doc --target html,pdf,epub,typst,docx,odt,latex --paper a4
Scripts/qualify-compiler.sh /tmp/qualification   # every target, checked by independent readers
```

- [Architecture and migration criteria](Docs/Architecture.md)
- [Contributor brief and first runnable example](AGENTS.md)
- [Markdown pilot input](Examples/Pilot.md)
- [As built: target graph, interfaces, measured counts and open boundaries](Docs/AS-BUILT.md)
