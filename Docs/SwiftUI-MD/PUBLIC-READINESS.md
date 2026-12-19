# Public-visibility readiness — 2026-12-09

The owner wants to switch the repository to public before the first release,
so that GitHub-hosted Actions minutes for public repositories apply. This is
**not a release**: nothing is published, tagged or announced.

## Findings

| Area | Result |
| --- | --- |
| Secrets | **None found.** Every commit on every ref (219 commits) was scanned for GitHub tokens, AWS, Slack, OpenAI and Google keys, private-key blocks, and `password`/`secret`/`api_key` assignments. No `.env`, key or credential file is tracked. |
| Workflow | `permissions: contents: read`. No `secrets.*`, no `pull_request_target`. Fork pull requests run without secrets. |
| Dependencies | All public: Swift-GFM, Swift-Highlight, Swift-KaTeX, Swift-Mermaid, Swift-Math-Engine. Public CI can resolve them. |
| Personal data | No addresses, local paths or host names in tracked files. Test fixtures use `example.com`/`example.org`. Qualification documents name the test machine as "MacBook arm64" with its OS and Xcode versions, which is harmless. |
| Commit metadata | Most commits carry the owner's personal commit e-mail address. When the repository is public, it is visible in every commit. See decision D2. |
| Licence | Apache-2.0 `LICENSE`; every own source and script file has an SPDX header. |
| **Private donor source** | **9 files (4,485 lines) are exact copies from the private ViewMarkdown repository.** They are in `Qualification/NR09A/Sources/CanonicalThemeWitness` and `Qualification/NR09B7/Sources/{ViewMarkdownPublication,CanonicalDefaultDonor}` (all except `main.swift`). They have no licence header and have been in the history since 2026-11-29. See decision D1. |
| Repository size | 287 tracked files and a 6 MB `.git`; no large binaries. |
| Branches | 41 remote branches, most of them merged or obsolete `wave/*`, `infra/*` and `integration/*` branches. |

## Changes in this slice

- **`.gitignore`:** adds `.DS_Store`, `.swiftpm/`, `__pycache__/` and `*.doccarchive`.
- **Workflow:**
  - the stale branch trigger `wave/nr09b-table-math-native` is removed;
  - the `edited` pull-request trigger is removed (editing a PR description re-ran the whole matrix);
  - concurrency per pull request: a newer push cancels the running qualification of the same PR, while pushes to main always complete. RED evidence must therefore finish before GREEN is pushed.
- **`SECURITY.md`:** private vulnerability reporting, and the renderer's inert boundaries as scope.
- **`CONTRIBUTING.md`:** wave discipline, tests, API baseline and licence of contributions.
- **README:** current pre-release status instead of the stale NR09B.6 status.

## Owner decisions (2026-12-09)

- **D1 — option A:** the ViewMarkdown donor copies are published under the
  Apache-2.0 licence for qualification only. They are recorded in `NOTICE`
  and in both qualification READMEs, and stay byte-identical.
- **D2 — option A:** the commit e-mail address in the history is accepted.
  The owner enables *Keep my email address private* for future commits.

## Options considered before switching

### D1 — ViewMarkdown donor copies

The NR09A and NR09B.7 qualifications use exact copies of ViewMarkdown source,
checked by Git blob, to prove that the native style contract and the embedded
default match the donor.

- **Option A (recommended if acceptable):** publish them. The owner owns the
  code. Before switching, add a short notice to both qualification READMEs: the
  files are copies of ViewMarkdown source, provided under this repository's
  Apache-2.0 licence for qualification only. Nothing else changes, and all
  qualifications keep working.
- **Option B:** keep ViewMarkdown private. Removing the files from the tree is
  not enough:
  - the history and the GitHub refs of closed pull requests
    (`refs/pull/*/head`) keep them reachable, and those refs cannot be deleted
    by a history rewrite;
  - in practice this means a new public repository with fresh history, or
    GitHub support removing the refs;
  - the donor-blob qualifications (NR09A, NR09B.7, and therefore the D.1/D.2
    comparisons) would have to move to a private qualification repository.

### D2 — commit e-mail address in history

- **Option A:** accept it, and enable GitHub's *Keep my email address private*
  for future commits.
- **Option B:** a fresh history; this combines with D1 option B.

### Repository settings (owner, in GitHub)

- Actions → *Require approval for first-time contributors* (default for
  public repositories; keep it).
- Security:
  - enable private vulnerability reporting, Dependabot alerts and secret
    scanning with push protection.
- Branch protection for `main`:
  - require the `core (ubuntu-24.04)` and `core (xcode-27)` checks;
  - no force-push.
- Delete the obsolete remote branches listed above. This session may push
  only its own branch.
- **Runner cost (verified 2026-12-09):** after the switch to public, the macOS
  job with label `xcode-27` (image `xcode-27-arm64`) ran in the standard
  "GitHub Actions" runner group while the account spending limit was
  exhausted, so it is not billed as a larger runner. No self-hosted runner
  is needed.
