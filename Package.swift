// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// 0.2.0 (P0-8, NR10.5 packaging A): the optional engine adapters are
// products of this package, each behind a package trait that is on by
// default. A host that depends on SwiftUI-MD by URL gets every product;
// `traits: []` (or a subset) removes an engine's code and its dependency,
// which SwiftPM then does not even fetch. The visible renderer and the
// semantic IR stay WebKit/HTML-free: only SwiftUIMDDiagrams (trait
// `Diagrams`) uses the diagram engines of Swift-Diagrams, among them
// Swift-Mermaid's offscreen WebKit producer. Owner decision
// 2026-12-10: KaTeX stays out of this package's graph; the transitional
// KaTeX+Mermaid provider remains in Adapters/SwiftUIMDRich until R6.
// 0.3.0: Swift-Diagrams (Mermaid, Vega-Lite, ECharts, AntV G2, Graphviz,
// PlantUML) replaces the
// Mermaid-only product.
var products: [Product] = [
    .library(name: "SwiftUIMDCore", targets: ["SwiftUIMDCore"]),
    .library(name: "SwiftUIMDHighlight", targets: ["SwiftUIMDHighlight"]),
    .library(name: "SwiftUIMDDocumentStyles", targets: ["SwiftUIMDDocumentStyles"]),
    // Portable block editor state: modes, focus, range, keys, commits.
    .library(name: "SwiftUIMDEditorCore", targets: ["SwiftUIMDEditorCore"]),
]
var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/ThorFuchs/Swift-GFM.git", from: "1.3.0"),
    .package(url: "https://github.com/ThorFuchs/Swift-Highlight.git", from: "1.1.0"),
    // DS01 (owner decision 2026-12-18): DocumentStyles is the one semantic
    // stylesheet of every view. Pre-1.0: minor-compatible range (NR01).
    .package(url: "https://github.com/ThorFuchs/Swift-DocStudio.git", .upToNextMinor(from: "0.8.0")),
]
var targets: [Target] = [
    .target(
        name: "SwiftUIMDCore",
        dependencies: [.product(name: "SwiftGFM", package: "Swift-GFM")]
    ),
    .testTarget(
        name: "SwiftUIMDCoreTests",
        dependencies: ["SwiftUIMDCore", .product(name: "SwiftGFM", package: "Swift-GFM")]
    ),
    .target(name: "SwiftUIMDEditorCore", dependencies: ["SwiftUIMDCore"]),
    .testTarget(name: "SwiftUIMDEditorCoreTests", dependencies: ["SwiftUIMDEditorCore", "SwiftUIMDCore"]),
    // Portable: typed code fences analysed by Swift-Highlight.
    .target(name: "SwiftUIMDHighlight", dependencies: [
        "SwiftUIMDCore",
        .product(name: "SwiftHighlight", package: "Swift-Highlight", condition: .when(traits: ["Highlighting"])),
    ]),
    // Portable: a DocumentStyles theme as the native semantic style snapshot
    // and the style inputs of rich-content artwork.
    .target(name: "SwiftUIMDDocumentStyles", dependencies: [
        "SwiftUIMDCore",
        .product(name: "DocumentStyles", package: "Swift-DocStudio"),
    ]),
    .testTarget(name: "SwiftUIMDDocumentStylesTests", dependencies: [
        "SwiftUIMDDocumentStyles", "SwiftUIMDCore",
        .product(name: "DocumentStyles", package: "Swift-DocStudio"),
    ]),
]

// SwiftPM resolves the manifest on the host. Apple SDK consumers use the
// native products; Linux can build/test the entire portable core independently.
#if os(macOS)
products += [
    .library(name: "SwiftUIMD", targets: ["SwiftUIMD"]),
    .library(name: "SwiftUIMDDiagrams", targets: ["SwiftUIMDDiagrams"]),
    .library(name: "SwiftUIMDMath", targets: ["SwiftUIMDMath"]),
    .executable(name: "SwiftUIMDSpecimen", targets: ["SwiftUIMDSpecimen"]),
    // Block editor: rendered rows, the active block as host-supplied source
    // editor, rendering on leaving a block. No dependency of its own.
    .library(name: "SwiftUIMDEditor", targets: ["SwiftUIMDEditor"]),
]
dependencies += [
    // Pre-1.0 producers: minor-compatible ranges (NR01).
    .package(url: "https://github.com/ThorFuchs/Swift-Diagrams.git", .upToNextMinor(from: "0.3.0")),
    // Swift Math Engine 1.0.1: stable API (one failure type, FormulaFailure).
    .package(url: "https://github.com/ThorFuchs/Swift-Math-Engine.git", .upToNextMinor(from: "1.0.1")),
]
targets += [
    .target(name: "SwiftUIMD", dependencies: ["SwiftUIMDCore", .product(name: "SwiftGFM", package: "Swift-GFM")]),
    // Diagrams of every Swift-Diagrams engine, as PDF artwork.
    .target(name: "SwiftUIMDDiagrams", dependencies: [
        "SwiftUIMD", "SwiftUIMDCore",
        .product(name: "Diagrams", package: "Swift-Diagrams", condition: .when(traits: ["Diagrams"])),
        .product(name: "DiagramEngines", package: "Swift-Diagrams", condition: .when(traits: ["Diagrams"])),
    ]),
    // Native math artwork with Swift Math Engine.
    .target(name: "SwiftUIMDMath", dependencies: [
        "SwiftUIMD", "SwiftUIMDCore",
        .product(name: "SwiftMathNative", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
    ]),
    .executableTarget(name: "SwiftUIMDSpecimen", dependencies: ["SwiftUIMD", "SwiftUIMDCore"]),
    .target(name: "SwiftUIMDEditor", dependencies: ["SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDEditorCore"]),
    .testTarget(name: "SwiftUIMDTests", dependencies: ["SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDEditor"]),
]
#endif

let package = Package(
    name: "SwiftUI-MD",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: products,
    traits: [
        .default(enabledTraits: ["Diagrams", "Math", "Highlighting"]),
        .trait(name: "Diagrams", description: "SwiftUIMDDiagrams: diagram artwork from Swift-Diagrams (Mermaid, Vega-Lite, ECharts, AntV G2, Graphviz, PlantUML)."),
        .trait(name: "Math", description: "SwiftUIMDMath: native math artwork with Swift Math Engine."),
        .trait(name: "Highlighting", description: "SwiftUIMDHighlight: code highlighting with Swift-Highlight."),
    ],
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v6]
)
