# NR09B.6c.1c — automatic table-cell image catalog binding

Exact base: qualified SwiftUI-MD main `fa392d31e2026071d360df4f4cf931dc0dbf596a`, tree `9715b63a7713ca2b890cdd8e524ea0726cccfec0`; [main CI](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46899134839). PR #29 is a separate baseline gate. This branch is a staged, tests-only RED candidate, not an accepted implementation.

## Observed source gap

NativeDocumentImages.prepareImages currently visits paragraph, heading, quote and list but skips table. NativeTableView already consumes MarkdownInlineView, which selects prepared images before the existing math presentation. Table math is admitted by the same revision-scoped math plan. Explicit semantic-table attachment composition is distinct from automatic host catalog binding.

## Contract

- Traverse actual table rows/cells in source order using existing prepared inline plans. Preserve the existing source-ordered global 32-image-attempt budget (including refused destinations), quote/list recursion and standalone paragraph policy. A single image in a table cell remains inline, never a standalone block.
- Combine host-admitted still images with the exact current math presentation without losing existing formula attachment IDs, native style, accessible text or literal fallback. No parser, URL resolution, fetch, new resource authority or dependency change.
- Missing/refused resources, stale catalog/source/style and revocation must preserve fallback and current math. Prepared images remain tied to exact native plan identities.
- Preserve all 103 portable and 73 existing native root tests. New native tests: tableCatalogBindsInlineImagesAndConservesCurrentMath; tableCatalogSharesGlobalAttemptBudgetInSourceOrder. Expected RED: 75 native starts, 73 existing native passes and exactly two new failing methods; all 103 portable pass. Actual execution not yet observed. Compile or runner failure is HOLD, not RED. Retain fallback/combined/revoked PNGs and exact-source receipts.
- Do not merge a RED candidate. Only after observed named RED, implement automatic traversal and qualify the same assertions, update the exact native GREEN inventory from 73 to 75 and run the complete matrix on current main baseline. No historical verifier rewrite in this RED slice.

## Following gates

NR09B.6c.2: recursive semantic quote/list composition and direct sequence reader. NR09B.6c.3: native raw HTML source paint, numbered endnotes, semantic code/rule/heading/paragraph and document composition. NR09B.7: one full semantic reader entry point with integrated rich providers, revision/appearance/layout/resource rebinding and per-role support matrix. NR09C: reader-only authorized links, endnote navigation and accessibility/keyboard review. NR09D: cross-renderer semantic comparison, including NR09B-C01. NR10: public API, package release, minimum OS runtime evidence and app integration plan. Keep NR07C native math engine switch deferred until its independent provider admission; no editor scope.

The historical NR10 reader audit precedes the merged table-math and portable endnote/structural-zoom/HTML-analysis work. This is a current narrow delta, not a claim that those remaining native compositions are already qualified.

## Observed RED and GREEN candidate

The exact RED head `8348b418d8892bb3ae5ffec59adaca0dedb23386` compiled under Xcode 27.2 / Apple Swift 6.4.2 and [macOS job 143589726089](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46917567767/job/143589726089) executed 75 unique native methods: 73 passed and exactly the two named new methods failed with nine issues (four budget assertions, five mixed-cell/pixel assertions). All 103 portable methods passed. Named starts/passes/failures reconciled independently against the exact successful PR #29 inventory; no missing or duplicate events. The producer checkout was the unchanged admitted revision. [RED evidence](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46917567767/artifacts/15624839173).

PR #29 subsequently merged through the protected rule at `26219dede128fe3cb655e3b8ceeec0c5a29e98d3` (tree `a1b72d82ceb28ddcc75ec05b8da5028736ac1b13`), after Linux/macOS qualification and the integrated iOS Simulator SDK compiler-target gate succeeded. The GREEN candidate integrates that exact main plus the original RED head; retains both original native tests byte-for-byte; extracts the existing shared inline image-binding path and calls it for table cells in row/cell order without standalone promotion. Refusals still count towards the single global 32-attempt budget. Existing paragraph, heading, quote and list behavior and the math merge/revision guards are retained. The current exact native inventory is raised to 75, and all three new PNGs are required by the existing macOS evidence step. No dependency, manifest or public API change. All current full-matrix gates, including the integrated iOS SDK floor and checkout custody, must pass before merge. No GREEN result is claimed yet.
