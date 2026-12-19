# NR09C.3b — Localized spoken and navigation strings

Owner decision 2026-12-09 (AGENTS.md, NR09C): navigation strings are
localized. This slice localizes every spoken and navigation text of
NR09C.1–3a, plus the existing marker, rule and reader-navigation chrome.

## Contract

- **One table.** `SemanticAccessibilityStrings` (Core, `Sendable`,
  `Hashable`) holds every text, in two built-in languages: English, the
  established text, and German.
  - `init(localeIdentifier:)` selects by language subtag (`de`, `de_CH`,
    `de-AT`, …). Any other language falls back to English explicitly.
  - `SemanticAccessibilityText`, the NR09C.2 API, delegates to `.english`
    unchanged.
- **Covered texts:**
  - block summaries (list, table, display formula);
  - inline formula and image labels;
  - link actions;
  - task markers ("Erledigte/Offene Aufgabe");
  - thematic break ("Trennlinie");
  - endnote label ("Fußnote n") and backlinks;
  - reader navigation: titles "Dokument", "Zitat n", "Eintrag …", and the
    chrome strings (back, hints, "Fokussieren auf", refused/unavailable).
- **Preparation identity.**
  - Inline attachment labels are prepared, so the language is a session
    input. It is part of the image-binding key and of the native preparation
    key.
  - The source view derives the language from `@Environment(\.locale)`.
  - Changing the language re-prepares labels but never re-parses the document
    or rebuilds the plan: `planBuilds` stays 1 and `nativePreparations` goes
    from 1 to 2.
- **View-time strings** (block summaries, markers, rule, endnote, backlinks,
  link actions) come from the presentation's locale through
  `nativeSemanticStrings`, which `NativeSemanticSequencePresentation` sets.
- **Reader navigation.** `NativeSemanticReaderNavigation(..., strings:)`
  generates its titles in the given language; its chrome uses the same
  strings.

## Tests

- Core:
  - `nr09c3bLocalizedStringsCoverEverySpokenAndNavigationText`
- Native (macOS):
  - `nr09c3bSessionPreparesSpokenLabelsInTheRequestedLanguage`
  - `nr09c3bReaderNavigationTitlesFollowTheSelectedStrings`
- Test inventories: Core 115 → 116, native 87 → 89.

## Known limitations (disclosed)

- **Built-in Swift tables, not a String Catalog.** This keeps the strings
  portable and deterministic on Linux without bundle resources. Hosts cannot
  add languages yet; a String Catalog or host-supplied table would need a
  scoped decision.
- **Still English:** visible loading/failure texts ("Preparing Markdown…",
  "Markdown preparation failed", "Original Markdown retained", deferred-leaf
  labels) and the Mermaid source label. They are outside navigation and
  accessibility.
- **Plural rules** cover English and German singular/plural only.
- **Not tested here:** what VoiceOver actually speaks in German is part of the
  owner-run review checklist.

## Evidence

- RED `a14aed6`: macOS CI failed exactly the three `nr09c3b*` tests: Core 116
  with 28 issues; native 89 with 5 issues. All other tests passed; English
  behaviour was unchanged.
- GREEN `6e9def0`:
  - `core (ubuntu-24.04)`: success.
  - `core (xcode-27)`: success. Core 116/116, native 89/89, with all adapters
    and NR08D qualification green.
