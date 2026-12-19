// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
// An Apple consumer of the native products under their existing module
// names, with the engine session beside them. macOS only: SwiftUI products
// are declared only when the engine manifest is evaluated on macOS.
import PackageDescription

let package = Package(
    name: "AppleClient",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(name: "Swift-Markdown-Engine", path: "../.."),
    ],
    targets: [
        .target(name: "AppleClient", dependencies: [
            .product(name: "SwiftUIMD", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDEditor", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftUIMDCore", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownSession", package: "Swift-Markdown-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
