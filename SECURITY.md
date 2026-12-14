# Security policy

SwiftUI-MD is pre-1.0 software. Security fixes are made on `main` and in the latest 0.x release only (0.2.x once 0.2.0 is tagged).

## Reporting a vulnerability

Please do not open a public issue for a security problem. Report it privately through GitHub's **Report a vulnerability** form on the repository's *Security* tab (private vulnerability reporting).

Include the affected commit, a minimal Markdown input or host setup that reproduces the problem, and its impact.

## Scope

The renderer is designed to be inert:

- it never opens a URL, fetches a resource or executes code;
- links become activatable only through a host-supplied authority;
- images require host-admitted bytes;
- raw HTML is shown as source.

A way to bypass any of these boundaries is in scope. So are crashes or unbounded work caused by Markdown input.
