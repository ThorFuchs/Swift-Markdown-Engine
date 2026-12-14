// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// 0.3.0: test harness. The SwiftUIMDDiagrams library is a product of the
// root package (trait `Diagrams`), which admits Swift-Diagrams 0.1.x (exact
// release, tag, lock and checkout are verified by CI).
let package = Package(
    name: "SwiftUIMDDiagrams",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [],
    dependencies: [
        .package(name: "SwiftUI-MD", path: "../..", traits: ["Diagrams"]),
    ],
    targets: [
        .testTarget(name: "SwiftUIMDDiagramsTests", dependencies: [
            .product(name: "SwiftUIMDDiagrams", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
