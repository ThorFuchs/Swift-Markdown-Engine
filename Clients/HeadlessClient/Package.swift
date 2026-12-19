// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
// An external consumer of the engine with every trait disabled. It imports
// the Swift-MD writer products under their existing module names and the
// engine's compiler, and must build without Swift-Math-Engine, Swift-Diagrams
// or any Apple framework.
import PackageDescription

let package = Package(
    name: "HeadlessClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Markdown-Engine", path: "../..", traits: []),
    ],
    targets: [
        .executableTarget(name: "HeadlessClient", dependencies: [
            .product(name: "SwiftMD", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftMDTypst", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownCompiler", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownEngineMath", package: "Swift-Markdown-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
