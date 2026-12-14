// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// 0.2.0 (P0-8): test harness. The SwiftUIMDMath library is a product of the
// root package (trait `Math`), which admits Swift Math Engine 1.0.x (NR10.4:
// exact release, tag, lock and checkout are verified by CI).
let package = Package(
    name: "SwiftUIMDMath",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [],
    dependencies: [
        .package(name: "SwiftUI-MD", path: "../..", traits: ["Math"]),
    ],
    targets: [
        .testTarget(name: "SwiftUIMDMathTests", dependencies: [
            .product(name: "SwiftUIMDMath", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
