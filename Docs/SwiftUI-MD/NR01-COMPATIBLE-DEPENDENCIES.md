# NR01.1 — compatible published dependency admission

Existing accepted navigation main `9d35d16ed72d344531ac17572c63df347372af1c` passed its [final-main run](https://github.com/ThorFuchs/SwiftUI-MD/actions/runs/47079323960). This candidate changes requirements, not renderer code, test inventories, SDK floors, or source/style authority.

| Package | Compatible range |
|---|---|
| Swift-GFM | >=1.2.0, <2.0.0 (required new typed table math API) |
| Swift-Highlight | >=1.1.0, <2.0.0 |
| Swift-KaTeX | >=0.2.1, <0.3.0 |
| Swift-Mermaid | >=0.1.5, <0.2.0 |

Swift-GFM 1.2.0 is a **proposed release**; see [Swift-GFM PR #18](https://github.com/ThorFuchs/Swift-GFM/pull/18). This branch is expected to HOLD at resolution until it is published. Do not reinterpret a successful prior SHA-pinned matrix as qualification of these ranges.

Active CI verifies exact released identity, correct repository, tag dereference, clean actual checkout, no graph drift, and overlapping producer equality across every scope; it preserves actual locks as evidence. Historical verifiers remain unchanged. Preserve all prior Linux/macOS test counts, native raster witnesses and iOS SDK deployment floors. Full range resolution and native qualification remain unobserved.

After actual main admission, propose private SwiftUI-MD 0.1.0 for the pre-alpha app consumer (no tag is created here). The app should use a compatible minor range for this 0.x SDK and retain the resolved lock. No public visibility change is requested.
