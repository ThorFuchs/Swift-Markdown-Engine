// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
// The candidate client build: this repository by path, traits off.
import PackageDescription

let package = Package(
    name: "WriterParityCandidate",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Markdown-Engine", path: "../../..", traits: []),
    ],
    targets: [
        .executableTarget(name: "WriterParity", dependencies: [
            .product(name: "SwiftMD", package: "Swift-Markdown-Engine"), .product(name: "SwiftMDHTML", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftMDText", package: "Swift-Markdown-Engine"), .product(name: "SwiftMDTypst", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftMDEPUB", package: "Swift-Markdown-Engine"), .product(name: "SwiftMDODT", package: "Swift-Markdown-Engine"),
            .product(name: "SwiftMDDOCX", package: "Swift-Markdown-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
