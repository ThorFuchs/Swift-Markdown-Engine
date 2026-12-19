# NR09B.6c.2 integration — recursive composition and native placement

Exact qualified main: `da61021301d375905ed6ea956ee296cc5ae48207` (tree `0a9a022029ff7ebc5e70c91dbbc90b4f1e3d060e`). Independent candidate parents:

- PR #32 portable composition GREEN candidate `6a32747b3ac812b6a950ae4bc819e2f74b40a395`, tree `be639b12790a6f1c644f1541221abf34158b862f`.
- PR #33 native outside-list/quote placement GREEN candidate `44edf4c37dbb775abce41ff8a589027627d76875`, tree `d023c02346898d69b294d65c2a97c31b27afa2ea`.

## Evidence boundary

The observed exact portable RED `4dec6b63b4f762982f557da70c903d1bb1816f88` has 103 previous portable passes plus exactly three expected failures on both platforms; 75 native regression passes. [Run 46927346634](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46927346634). The observed native RED `6b2b95db61751a95f12b4b9c6ef973a486edf033` has 75 previous native passes plus exactly three expected failures; 103 portable passes. [Run 46927674949](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46927674949). Qualified main post-merge [run 46924876443](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/46924876443) passed both platforms and iOS SDK floor. As of integration construction, individual GREEN runs have not been observed. Both PR titles were updated to accurately identify GREEN candidates and request their normal edited-event qualification. Do not equate implementation with acceptance.

## Conservation

This integration candidate contains the exact union of both candidate trees. Both production implementations, both witness test blobs, and the native PNG workflow are copied unchanged. The only overlap is the existing inventory checker; reconcile its independent changes to 106 portable and 78 native methods. Keep 6+1 highlight, 17 donor/style, 7 rich and 2 integrated methods and the integrated iOS-SDK/producer custody gates. Require the four new native placement PNGs (outside-list, quote, nested-wide, nested-narrow) and all previously required evidence. No manifest, dependency or platform-floor change. No baseline code changes. Expected aggregate Linux 129, macOS 217 test methods (not an execution claim).

## Acceptance

Run full exact candidate CI, including named inventories and artifacts. Independently reconcile the original RED and GREEN method identities. Both independent GREEN candidates must qualify before this integration is eligible to merge; the integrated candidate must itself qualify on the exact current protected main, retain both parents and undergo post-merge qualification. No bypass, squash, rebase or history deletion. Supersede PRs #32/#33 only after proven ancestry and integration acceptance. This candidate consolidates two reusable building blocks; it does not yet introduce the automatic full recursive native document entry point.

NR09B.6c.2b.2 follows: consume the immutable composition plan recursively, prepare list/quote children at their admitted widths and original role context, and dispatch leaves without reparsing, resource lookup or duplicate local spacing. Use an explicit bounded fallback/refusal policy for unsupported inside markers, deferred endnotes and rich leaf cases; actual inside inline flow and tight-list trimming need their own evidence. Focused Sequence Rendering (.2c) and unified rich-provider rebind (.7) remain separate. No editor or pagination scope.
