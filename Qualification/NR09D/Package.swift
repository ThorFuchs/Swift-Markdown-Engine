// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// NR09D.2 qualification only: the donor stylesheet is evaluated by WebKit
// here, never in the root package or the visible native renderer.
let package = Package(
    name: "SwiftUIMDCrossRendererQualification",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(name: "SwiftUI-MD", path: "../..", traits: []),
        .package(path: "../NR09A"),
        .package(url: "https://github.com/ThorFuchs/Swift-GFM.git", from: "1.3.0"),
    ],
    targets: [
        .testTarget(name: "CrossRendererComparisonTests", dependencies: [
            .product(name: "CanonicalThemeWitness", package: "NR09A"),
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
            .product(name: "SwiftUIMD", package: "SwiftUI-MD"),
            .product(name: "SwiftGFM", package: "Swift-GFM"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
