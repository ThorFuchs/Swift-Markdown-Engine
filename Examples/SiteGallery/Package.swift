// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Produces every output the documentation site shows: Docs/DOCS-SITE.md.
var dependencies: [Target.Dependency] = [
    .product(name: "SwiftMD", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownSemantics", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownCompiler", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownSession", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownEngineMath", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownEngineDiagrams", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownEngineHighlight", package: "Swift-Markdown-Engine"),
    .product(name: "MarkdownEnginePDF", package: "Swift-Markdown-Engine"),
    .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
    .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine"),
    .product(name: "DiagramEngines", package: "Swift-Diagram-Engine"),
    // The themes name fonts, and a build machine has to have them.
    .product(name: "FontPackSans", package: "Swift-Fonts"),
    .product(name: "FontPackSerif", package: "Swift-Fonts"),
    .product(name: "FontPackMono", package: "Swift-Fonts"),
    .product(name: "FontPackMath", package: "Swift-Fonts"),
]
#if os(macOS)
dependencies += [
    .product(name: "SwiftUIMD", package: "Swift-Markdown-Engine"),
    .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
    .product(name: "SwiftUIMDMath", package: "Swift-Markdown-Engine"),
    .product(name: "SwiftUIMDDiagrams", package: "Swift-Markdown-Engine"),
    .product(name: "SwiftUIMDHighlight", package: "Swift-Markdown-Engine"),
    .product(name: "SwiftUIMDDocumentStyles", package: "Swift-Markdown-Engine"),
]
#endif

let package = Package(
    name: "SiteGallery",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Markdown-Engine", path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", "0.1.0"..<"2.0.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", from: "0.8.0"),
    ],
    targets: [.executableTarget(name: "SiteGallery", dependencies: dependencies)],
    swiftLanguageModes: [.v6]
)
