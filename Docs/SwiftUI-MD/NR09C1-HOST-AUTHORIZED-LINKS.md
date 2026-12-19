# NR09C.1 — Host-authorized links

Owner decision 2026-12-09 (AGENTS.md, NR09C): links become activatable only
through a host-supplied authority. The renderer never opens a URL itself.

## Contract

- **Core walker.** `SemanticCompoundCompositionPlan.linkOccurrences` lists the
  typed link runs of paragraphs, headings and table cells in document order.
  Contiguous runs with an equal `LinkReference` form one occurrence. The
  destination is parsed strictly with `URL(string:encodingInvalidCharacters: false)`.
  An empty or invalid destination yields `url == nil` and is refused; it is
  never percent-repaired. Ids are revision-scoped.
- **Authority.** `NativeLinkAuthority` (`@MainActor`, class) has two methods:
  - `admits(_:)` is asked once per occurrence and revision, at preparation,
    never in a view body. Invalid destinations are refused before the host is
    asked.
  - `activate(_:)` is the only activation path.
- **Grants.** `NativeSemanticLinks.prepare(authority:plan:)` binds each
  admitted occurrence to an opaque `swiftuimd-link://` token that carries no
  destination. The grant has a budget of 512 occurrences; anything over it is
  refused visibly and still rendered as text.
- **Projection.** Only admitted runs get the `.link` attribute, so VoiceOver
  announces real links and nothing else.
- **Routing.** Every semantic presentation installs an `openURL` action:
  - own tokens of the current revision reach `activate`;
  - everything else, including external URLs and foreign-revision tokens, is
    `.discarded`.
- **Without an authority**, links stay inert, styled text.
- **Revision.** A grant of another revision passed to the sequence renderer
  throws `.foreignRevision`. The session caches grants per
  `(revision, authority identity)`.
- **Public API.** `MarkdownView(..., links:)` and `NativeRichMarkdownView(..., links:)`.

## Tests

- Core:
  - `nr09cPlanCollectsTypedLinkOccurrencesWithStrictURLs`
- Native (macOS):
  - `nr09c1LinksStayInertWithoutHostAuthority`
  - `nr09c1HostAdmittedLinksCarryOpaqueRevisionTokens`
  - `nr09c1RoutingReachesOnlyTheHostForOwnTokens`
  - `nr09c1LinkBudgetRefusesExcessOccurrencesVisibly`
  - `nr09c1SessionBindsLinkAuthorityPerRevision`
- Test inventories: Core 112 → 113, native 75 → 80.

## Status

- RED: the plumbing and stubs are in place. The portable RED was verified on
  Linux with Swift 6.4.3: 113 tests, exactly 1 expected failure (`links.count == 6`).
- GREEN: the Core walker groups contiguous equal-reference runs. `NativeSemanticLinks`
  asks the host only for valid destinations within the budget; each token
  encodes the revision and the admission index. `route` resolves only its own
  token table. Portable: 113/113 on Linux (Swift 6.4.3). The native tests are
  verified by macOS CI (`core (xcode-27)`).
- CI on `1c89e02`: `core (ubuntu-24.04)` success (Core 113/113);
  `core (xcode-27)` success (Core 113, native 80/80 including the five
  `nr09c1*` tests, adapters unchanged).
- Disclosure: the native RED was not observed failing on macOS. The RED
  commit `169e5a7` did not compile there because of a nested `#require`
  (recursive macro expansion), fixed in `1c89e02`. Only the portable RED is
  evidenced (Ubuntu CI and local: 1 expected failure).

## Known limitations (disclosed)

- Adjacent distinct links with an equal destination and title merge into one
  occurrence. The typed IR carries no link-node identity.
- An image attachment inside a link does not carry the link token.
- SwiftUI may tint admitted link runs with the accent colour instead of the
  semantic foreground. This is not yet measured.
- Keyboard focus traversal of links is SwiftUI's own. Manual VoiceOver and
  keyboard review is the owner-run acceptance gate of the wave.
