// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Markdown Gallery: a reference for Markdown that shows every command with its source and the engine's native
// result, for macOS 27, iOS 27 and iPadOS 27. It lives in the engine repository and builds against the engine
// in the same checkout (`path: "../.."`), so a change to the engine shows up here at once.
//
// It is a package of its own: the engine's manifest keeps its platform floor and never depends on an editor.
// `MarkdownReference` holds the content and is portable, so Linux reads every example as the app does.
// `MarkdownGallery` holds the whole interface; the Mac app here and an app for iPhone and iPad only wrap it.

var products: [Product] = [
    .library(name: "MarkdownReference", targets: ["MarkdownReference"])
]
var dependencies: [Package.Dependency] = [
    .package(name: "Swift-Markdown-Engine", path: "../..")
]
var targets: [Target] = [
    .target(
        name: "MarkdownReference",
        dependencies: [
            .product(name: "MarkdownSemantics", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownSession", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
        ],
        resources: [.copy("Resources/Reference")]),
    .testTarget(
        name: "MarkdownReferenceTests",
        dependencies: [
            "MarkdownReference",
            .product(name: "MarkdownSemantics", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownSession", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
        ]),
]

#if os(macOS)
products += [
    .library(name: "MarkdownGallery", targets: ["MarkdownGallery"]),
    .executable(name: "markdown-gallery", targets: ["MarkdownGalleryMac"]),
]
dependencies += [
    // The reader themes and PaperAndGlass.
    .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0"),
    // The source editor and its Markdown grammar; `codeEditorSizing` is new in 1.13.
    .package(url: "https://github.com/ThorFuchs/Swift-Highlight.git", from: "1.13.0"),
]
targets += [
    .target(
        name: "MarkdownGallery",
        dependencies: [
            "MarkdownReference",
            .product(name: "SwiftUIMD", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDMath", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDDiagrams", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDHighlight", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDDocumentStyles", package: "Swift-Markdown-Engine"),
            .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
            .product(name: "PaperAndGlass", package: "Swift-Style-Engine"),
            .product(name: "SwiftHighlight", package: "Swift-Highlight"),
            .product(name: "SwiftHighlightApple", package: "Swift-Highlight"),
            .product(name: "SwiftHighlightSwiftUI", package: "Swift-Highlight"),
            .product(name: "SwiftHighlightEditor", package: "Swift-Highlight"),
        ]),
    .executableTarget(name: "MarkdownGalleryMac", dependencies: ["MarkdownGallery"]),
    .testTarget(name: "MarkdownGalleryTests", dependencies: [
        "MarkdownGallery", "MarkdownReference",
        .product(name: "SwiftUIMD", package: "Swift-Markdown-Engine"),
        .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
        .product(name: "SwiftUIMDMath", package: "Swift-Markdown-Engine"),
        .product(name: "SwiftUIMDDiagrams", package: "Swift-Markdown-Engine"),
    ]),
]
#endif

let package = Package(
    name: "MarkdownGallery",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: products,
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v6]
)
