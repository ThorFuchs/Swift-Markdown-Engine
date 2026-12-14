// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Transitional KaTeX + Mermaid provider (NR07A). Owner decision 2026-12-10:
// KaTeX stays out of the root package's graph, so this provider stays in
// this local package until KaTeX is retired (R6). The root package's
// `Diagrams` trait provides Mermaid alone (SwiftUIMDMermaid).
let package = Package(
    name: "SwiftUIMDRich",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SwiftUIMDRich", targets: ["SwiftUIMDRich"]),
        .executable(name: "SwiftUIMDRichSpecimen", targets: ["SwiftUIMDRichSpecimen"]),
    ],
    dependencies: [
        .package(name: "SwiftUI-MD", path: "../..", traits: ["Diagrams"]),
        .package(url: "https://github.com/ThorFuchs/Swift-KaTeX.git", .upToNextMinor(from: "0.2.1")),
        .package(url: "https://github.com/ThorFuchs/Swift-Mermaid.git", .upToNextMinor(from: "0.1.5")),
    ],
    targets: [
        .target(name: "SwiftUIMDRich", dependencies: [
            .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
            .product(name: "KaTeX", package: "Swift-KaTeX"),
            .product(name: "Mermaid", package: "Swift-Mermaid"),
        ]),
        .executableTarget(name: "SwiftUIMDRichSpecimen", dependencies: ["SwiftUIMDRich",
            .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD")]),
        .testTarget(name: "SwiftUIMDRichTests", dependencies: [
            "SwiftUIMDRich", .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDMermaid", package: "SwiftUI-MD"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
