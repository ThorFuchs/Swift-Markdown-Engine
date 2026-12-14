// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// The two donor files are compiled only in this qualification graph.
// The production Core never links the app or its CSS projector.
let package = Package(
    name: "SwiftUIMDSemanticStyleQualification",
    platforms: [.macOS(.v15), .iOS(.v18)],
    // NR09D: the cross-renderer qualification consumes the same donor model.
    products: [.library(name: "CanonicalThemeWitness", targets: ["CanonicalThemeWitness"])],
    dependencies: [.package(name: "SwiftUI-MD", path: "../..", traits: [])],
    targets: [
        .target(name: "CanonicalThemeWitness"),
        .testTarget(name: "SemanticStyleWitnessTests", dependencies: [
            "CanonicalThemeWitness",
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
