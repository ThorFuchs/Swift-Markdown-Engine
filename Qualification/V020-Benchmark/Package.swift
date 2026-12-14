// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// 0.2.0 (P1): release-build benchmark of the portable edit path. Measurement
// only; no gate on absolute times.
let package = Package(
    name: "V020EditBenchmark",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "SwiftUI-MD", path: "../..", traits: [])],
    targets: [
        .executableTarget(name: "EditBenchmark", dependencies: [
            .product(name: "SwiftUIMDCore", package: "SwiftUI-MD"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
