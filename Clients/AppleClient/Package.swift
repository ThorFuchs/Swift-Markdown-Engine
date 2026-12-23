// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
// An Apple consumer of the native products under their existing module
// names, with the engine session and both real providers beside them. macOS only: SwiftUI products
// are declared only when the engine manifest is evaluated on macOS.
import PackageDescription

let package = Package(
    name: "AppleClient",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(name: "Swift-Markdown-Engine", path: "../.."),
        // The Diagram Engine the engine depends on, for `DiagramRuntime.standard()`.
        .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", .upToNextMinor(from: "0.7.0")),
    ],
    targets: [
        .target(name: "AppleClient", dependencies: [
            .product(name: "SwiftUIMD", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDEditor", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownSession", package: "Swift-Markdown-Engine"),
            // Both real providers: Swift Math Engine and the Diagram Engine runtime.
            .product(name: "MarkdownEngineMath", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownEngineDiagrams", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDDiagrams", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDMath", package: "Swift-Markdown-Engine"),
            .product(name: "DiagramEngines", package: "Swift-Diagram-Engine"),
            .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
