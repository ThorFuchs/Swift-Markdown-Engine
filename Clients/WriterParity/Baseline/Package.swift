// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
// The old client build: Swift-MD by URL at its ADR baseline revision.
import PackageDescription

let package = Package(
    name: "WriterParityBaseline",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-MD.git", revision: "60b6ad0504f86d3de5b660238cdaf683f9bf9fa7"),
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
