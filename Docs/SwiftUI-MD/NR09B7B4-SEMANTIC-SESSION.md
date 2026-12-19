# NR09B.7b.4 — semantic presentation session

**Status:** test-first candidate on `claude/peaceful-meitner-im06w9` (PR #40),
stacked on NR09B.7b.3. This is the last slice of NR09B.7b. It joins the
binding slices into one lifecycle. The public views switch to it in NR09B.7c,
together with the legacy removal and V1 refusal.

## Request identity

`SemanticMarkdownRequest` identifies one presentation by:

- the source request: bytes, configuration and math recognition;
- the complete admitted `SemanticStyleSnapshot`;
- the reader adjustments.

Appearance, width and host bindings are presentation inputs, not parse keys.

## Session

`NativeSemanticDocumentSession` is internal to the main actor. It caches each
layer under its own key:

| Layer | Key |
| --- | --- |
| Portable document | Source request (shared `MarkdownPreparationCache`) |
| Semantic plan | Revision + style + adjustments + appearance |
| Images | Revision + catalog identity |
| Highlight analysis | Revision + provider instance |
| Rich resolutions | Revision + appearance + math point size + provider instance |
| Native preparation | Plan + whole-point width + set of inline attachment IDs |

Pipeline:

1. Prepare the document and the plan.
2. Bind the images.
3. Publish the first readable preparation.
4. Analyze highlights once, then publish.
5. Run a sequential, bounded rich batch:
   - at most 32 occurrences;
   - at most 32 MiB in total;
   - same-request and inline-metrics checks.

   Each completed occurrence is published. An inline formula re-prepares the
   text layout only when the attachment set changes.

Rules the session keeps:

- Code highlight projection follows every new preparation and appearance
  theme.
- A width change reuses every binding and re-prepares only the native layout.
- An obsolete generation never publishes.
- Another source, style or appearance shows `.loading`, never the old result.
- Another width or binding set keeps the readable previous result until the
  new one is ready.
- Failures are visible.
- No provider is started without an explicit host instance.

## Tests

The native inventory goes from 101 to 104. The three new tests use the
embedded canonical default:

- `nr09b7SemanticSessionReusesLayersAcrossWidthAndAppearance`
- `nr09b7SemanticSessionBindsProvidersAndCatalogIntoOnePresentation`
- `nr09b7SemanticSessionNeverPublishesAnObsoleteGeneration`

RED scaffold: the session prepares the source but never publishes a
presentation. Expected RED: native 104 start, 101 pass, and exactly the three
new witnesses fail. Portable is unchanged at 112. No dependency, pin or
platform floor changes.

GREEN connects the pipeline described above. The native result is confirmed
only by macOS CI.

## Observed CI evidence

- RED `63a53b5` on macOS: native 104 start. Exactly the three session
  witnesses failed (`.notReady`). Portable passed 112/112.
- GREEN `34f3245`: macOS and Linux both green.
