# Third-party notices

Swift-MD depends on one package, Swift-GFM, which includes cmark-gfm.

| Dependency | License | Files |
| --- | --- | --- |
| Swift-GFM | Apache-2.0 | `SwiftGFM-Apache-2.0.txt`, `SwiftGFM-NOTICE.txt` |
| cmark-gfm, included in Swift-GFM | BSD-2-Clause and others, see the file | `cmark-gfm-COPYING.txt` |

`SwiftGFM-NOTICE.txt` is Swift-GFM's notice as published. Its reference to
`Vendor/GitHubCMark/COPYING` corresponds to `cmark-gfm-COPYING.txt` here.
`Package.resolved` pins the exact version. Review these notices again when a
dependency changes.

`StaticLinux` holds the licenses of what the finished Linux programs link in from Swift 6.4.2's static Linux SDK:
the Swift runtime and Foundation, ICU, libxml2, musl, musl-fts, mimalloc and LLVM's C++ runtime.
`Scripts/package_cli.py` adds them to the archives, with the licenses of every package in the program's graph.
