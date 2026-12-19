# Starting work on Swift Markdown Engine

Read [ADR 0001](Docs/Architecture.md). For an implementation assignment, own the migration in this repository from the first working client through the target writers. Start with the experiment below. Choose local tasks and PR boundaries independently.

## First working client

1. Inspect the current tree, open PRs and upstream changes. Record the resolved SHAs. The pinned references in the ADR are review baselines. If the root manifest is absent, start with Swift-MD, then integrate the portable SwiftUI-MD targets. Port relevant tests with the code. Keep Apple integration conditional. Do not copy upstream workflows or publish changes to source repositories.
2. Run `swift --version`, `swift package dump-package`, `swift package show-dependencies --format json` and `swift test` in each available baseline and then in the candidate. Verify actual test counts. Use an external package importing `SwiftMD` and `SwiftMDTypst`, plus an Apple client with `SwiftUIMD` and `SwiftUIMDEditor`. Exercise a minimal `traits: []` consumer independently of defaults.
3. Feed [Pilot.md](Examples/Pilot.md) to a headless client and a session using `MarkdownParseProfile.viewMarkdownV1`. Instrument parse counts. From the same snapshot produce an inspectable semantic trace, a real text or HTML writer result, and a lazy block plan. Add a thin CLI over that API. Compare the trace rather than screen geometry. Include a reference, a footnote, a table, two distinct inline occurrences of `x^2`, one display fraction, Mermaid and PlantUML. The math inside the text fence must remain literal.
4. Use the [byte ranges and expected digests](Examples/Pilot.expected.json) for the LF input. Stream the same bytes with cuts inside `Ü`, the opening fence, the display delimiter and the final footnote. Finish the stream and compare it with a fresh full parse. Repeat with CRLF and a BOM, recomputing the original byte offsets for that variant. Start a delayed render for the second inline formula, replace only that formula with `x^3` and deliver the old result last. Check source spans, untouched block identities, updated context and rejection of the old result. A frozen build of the first revision must still contain the original value.
5. Exercise a missing diagram provider, a changed render width and exhausted resource budget. Prove that the preview retains source and diagnostics and that strict publication leaves no partial output. Use a real provider for at least one path and distinguish deterministic test doubles. Add a separate ordered macro regression.

## One architecture checkpoint

Once both paths execute, include one **as-built** note in the first relevant PR or a versioned design note. Show the real target graph, one source-to-output trace, provider versions, measured parse and render counts, test commands, uncovered platforms and any boundary that still needs a decision. Provide a permalink to that evidence. Do not include private consumer information. Continue independently with EPUB, Typst, DOCX and the other products. Revisit the note only if the boundary changes.

Keep release tags, downstream pins, package retirement and repository transfers outside this migration assignment. Preserve a reversible old-client build until a consumer explicitly switches.
