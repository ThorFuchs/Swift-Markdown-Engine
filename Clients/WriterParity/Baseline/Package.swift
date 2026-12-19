// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
// The old client build: Swift-MD by URL at its last release, 3.1.0 (dddb7cf).
import PackageDescription

let package = Package(
    name: "WriterParityBaseline",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-MD.git", exact: "3.1.0"),
    ],
    targets: [
        .executableTarget(name: "WriterParity", dependencies: [
            .product(name: "SwiftMD", package: "Swift-MD"), .product(name: "SwiftMDHTML", package: "Swift-MD"),
            .product(name: "SwiftMDText", package: "Swift-MD"), .product(name: "SwiftMDTypst", package: "Swift-MD"),
            .product(name: "SwiftMDEPUB", package: "Swift-MD"), .product(name: "SwiftMDODT", package: "Swift-MD"),
            .product(name: "SwiftMDDOCX", package: "Swift-MD"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
