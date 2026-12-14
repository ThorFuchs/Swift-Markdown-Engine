// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// NR10.5 R0: measurement only. Start and render costs of the existing
// engines (Swift Math Engine, KaTeX, Mermaid) through their adapters.
let package = Package(
    name: "NR105EngineCosts",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        // 0.2.0 (P0-8): math is a trait-guarded root product; the
        // transitional KaTeX + Mermaid provider stays in its local package.
        .package(name: "SwiftUI-MD", path: "../../..", traits: ["Math"]),
        .package(name: "SwiftUIMDRich", path: "../../../Adapters/SwiftUIMDRich"),
    ],
    targets: [
        .testTarget(name: "EngineCostTests", dependencies: [
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDMath", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDRich", package: "SwiftUIMDRich"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
