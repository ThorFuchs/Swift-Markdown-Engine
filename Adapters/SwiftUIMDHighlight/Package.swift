// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// 0.2.0 (P0-8): test and specimen harness. The SwiftUIMDHighlight library
// is a product of the root package (trait `Highlighting`), so hosts resolve
// it by URL; this package keeps its tests and specimen.
var products: [Product] = []
var targets: [Target] = [
    .testTarget(name: "SwiftUIMDHighlightTests", dependencies: [
        .product(name: "SwiftUIMDHighlight", package: "SwiftUI-MD"),
        .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
    ]),
]

#if os(macOS)
products.append(.executable(name: "SwiftUIMDHighlightSpecimen", targets: ["SwiftUIMDHighlightSpecimen"]))
targets += [
    .executableTarget(name: "SwiftUIMDHighlightSpecimen", dependencies: [
        .product(name: "SwiftUIMDHighlight", package: "SwiftUI-MD"),
        .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
    ]),
    .testTarget(name: "SwiftUIMDHighlightNativeTests", dependencies: [
        .product(name: "SwiftUIMDHighlight", package: "SwiftUI-MD"),
        .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
        .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
    ]),
]
#endif

let package = Package(
    name: "SwiftUIMDHighlight",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: products,
    dependencies: [
        .package(name: "SwiftUI-MD", path: "../..", traits: ["Highlighting"]),
    ],
    targets: targets,
    swiftLanguageModes: [.v6]
)
