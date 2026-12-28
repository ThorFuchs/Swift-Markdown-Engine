// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// The programs of the documentation site. CI builds and runs them
// and the page shows their source and output, so they always fit the current API.
let package = Package(
    name: "QuickStart",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Markdown-Engine", path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0"),
    ],
    targets: [
        .executableTarget(name: "BuildDocument", dependencies: [
            .product(name: "MarkdownCompiler", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownEngineMath", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownEnginePDF", package: "Swift-Markdown-Engine"),
        ]),
        .executableTarget(name: "ThemedDocument", dependencies: [
            .product(name: "MarkdownCompiler", package: "Swift-Markdown-Engine"),
            .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
        ]),
        .executableTarget(name: "LiveDocument", dependencies: [
            .product(name: "MarkdownSession", package: "Swift-Markdown-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
