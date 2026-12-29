// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift Markdown Engine: one package for the headless compiler (Swift-MD
// writers) and the native presentation layer (SwiftUI-MD), see
// Docs/Architecture.md (ADR 0001).
//
// Module names, writer imports, conditional Apple platforms and the optional
// traits of both source packages are kept unchanged. The headless graph
// (SwiftMD*, MarkdownEngine*) never depends on SwiftUI; the Apple-only
// SwiftUI targets are declared only when the manifest is evaluated on macOS,
// exactly as SwiftUI-MD did.

var products: [Product] = [
    // Swift-MD 60b6ad0: semantic model and writers.
    .library(name: "SwiftMD", targets: ["SwiftMD"]),
    .library(name: "SwiftMDHTML", targets: ["SwiftMDHTML"]),
    .library(name: "SwiftMDTypst", targets: ["SwiftMDTypst"]),
    .library(name: "SwiftMDEPUB", targets: ["SwiftMDEPUB"]),
    .library(name: "SwiftMDODT", targets: ["SwiftMDODT"]),
    .library(name: "SwiftMDDOCX", targets: ["SwiftMDDOCX"]),
    .library(name: "SwiftMDText", targets: ["SwiftMDText"]),
    .library(name: "SwiftMDExport", targets: ["SwiftMDExport"]),
    // SwiftUI-MD 709102a: portable preparation.
    .library(name: "SwiftUIMDCore", targets: ["SwiftUIMDCore"]),
    .library(name: "SwiftUIMDHighlight", targets: ["SwiftUIMDHighlight"]),
    .library(name: "SwiftUIMDDocumentStyles", targets: ["SwiftUIMDDocumentStyles"]),
    // SwiftUI-MD PR 60: portable block editor state: modes, focus, range, keys, commits.
    .library(name: "SwiftUIMDEditorCore", targets: ["SwiftUIMDEditorCore"]),
    // Engine (ADR 0001): one semantic snapshot, two execution paths.
    .library(name: "MarkdownSemantics", targets: ["MarkdownSemantics"]),
    // Artifact resolution and writer binding without writers or publisher.
    .library(name: "MarkdownArtifacts", targets: ["MarkdownArtifacts"]),
    .library(name: "MarkdownCompiler", targets: ["MarkdownCompiler"]),
    .library(name: "MarkdownSession", targets: ["MarkdownSession"]),
    .library(name: "MarkdownSessionEditing", targets: ["MarkdownSessionEditing"]),
    .library(name: "MarkdownEngineMath", targets: ["MarkdownEngineMath"]),
    .library(name: "MarkdownEngineDiagrams", targets: ["MarkdownEngineDiagrams"]),
    .library(name: "MarkdownEngineHighlight", targets: ["MarkdownEngineHighlight"]),
    .library(name: "MarkdownEnginePDF", targets: ["MarkdownEnginePDF"]),
    .executable(name: "swift-markdown", targets: ["swift-markdown"]),
    // The short name of the same tool.
    .executable(name: "mdc", targets: ["mdc"]),
]

// Platform packages are accepted up to their next major version, also below 1.0. A narrower range or a pin would
// keep an app from resolving their newest releases together.
var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/ThorFuchs/Swift-GFM.git", from: "1.3.0"),
    .package(url: "https://github.com/ThorFuchs/Swift-Highlight.git", from: "1.1.0"),
    // The deterministic stored archives of the EPUB, DOCX and ODT writers.
    .package(url: "https://github.com/ThorFuchs/Swift-ZIP.git", from: "0.1.0"),
    // Front matter: YAML 1.2 values as Swift-JSON `JSON`.
    .package(url: "https://github.com/ThorFuchs/Swift-YAML.git", from: "1.1.0"),
    .package(url: "https://github.com/ThorFuchs/Swift-JSON.git", from: "2.0.0"),
    // DocumentStyles. Swift-DocStudio declares the same module, so a graph holds only one of the two.
    // Called Swift-Styles before 2.0.
    .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0"),
    // Trait `Math`: SwiftUIMDMath on Apple platforms, MarkdownEngineMath everywhere.
    .package(url: "https://github.com/ThorFuchs/Swift-Math-Engine.git", from: "1.4.0"),
    // Trait `Diagrams`: SwiftUIMDDiagrams on Apple platforms, MarkdownEngineDiagrams everywhere.
    // Replaces Swift-Diagrams 0.3, whose products the Diagram Engine keeps, so `Diagrams` exists once.
    .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", from: "0.8.0"),
    // Trait `PDF`: MarkdownEnginePDF typesets the Typst target with the embedded Typst compiler.
    .package(url: "https://github.com/ThorFuchs/Swift-Typst.git", from: "1.7.0"),
]

let gfm = Target.Dependency.product(name: "SwiftGFM", package: "Swift-GFM")

var targets: [Target] = [
    // MARK: Swift-MD
    // The comments that mark pages, read the same way by the exports and the native views.
    .target(name: "MarkdownPageMarks"),
    .target(name: "SwiftMD", dependencies: ["MarkdownPageMarks", gfm, .product(name: "ZIPFormat", package: "Swift-ZIP")]),
    .target(name: "SwiftMDHTML", dependencies: ["SwiftMD", gfm]),
    .target(name: "SwiftMDTypst", dependencies: ["SwiftMD", gfm]),
    .target(name: "SwiftMDEPUB", dependencies: ["SwiftMD", "SwiftMDHTML"]),
    .target(name: "SwiftMDODT", dependencies: ["SwiftMD", gfm]),
    .target(name: "SwiftMDDOCX", dependencies: ["SwiftMD", gfm]),
    .target(name: "SwiftMDText", dependencies: ["SwiftMD", gfm]),
    .target(name: "SwiftMDExport", dependencies: ["SwiftMD", "SwiftMDHTML"]),
    .target(name: "SwiftMDTestSupport", dependencies: ["SwiftMD"], path: "Tests/SwiftMDTestSupport"),
    .testTarget(name: "SwiftMDTests", dependencies: ["SwiftMD", gfm]),
    .testTarget(name: "SwiftMDHTMLTests", dependencies: ["SwiftMDHTML", "SwiftMD", "SwiftMDTestSupport"]),
    .testTarget(name: "SwiftMDTypstTests", dependencies: ["SwiftMDTypst", "SwiftMD", "SwiftMDTestSupport"]),
    .testTarget(name: "SwiftMDEPUBTests", dependencies: ["SwiftMDEPUB", "SwiftMD", "SwiftMDTestSupport"]),
    .testTarget(name: "SwiftMDODTTests", dependencies: ["SwiftMDODT", "SwiftMD", "SwiftMDTestSupport"]),
    .testTarget(name: "SwiftMDDOCXTests", dependencies: ["SwiftMDDOCX", "SwiftMD", "SwiftMDTestSupport"]),
    .testTarget(name: "SwiftMDTextTests", dependencies: ["SwiftMDText", "SwiftMD", "SwiftMDTestSupport"]),
    .testTarget(
        name: "SwiftMDExportTests", dependencies: ["SwiftMDExport", "SwiftMDHTML", "SwiftMD", "SwiftMDTestSupport"]),

    // MARK: SwiftUI-MD, portable
    .target(name: "SwiftUIMDCore", dependencies: [
        "MarkdownPageMarks", gfm,
        // The shared role and property vocabulary; Foundation only.
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
    ]),
    .testTarget(name: "SwiftUIMDCoreTests", dependencies: [
        "SwiftUIMDCore", gfm,
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
    ]),
    .target(name: "SwiftUIMDEditorCore", dependencies: ["SwiftUIMDCore"]),
    .testTarget(name: "SwiftUIMDEditorCoreTests", dependencies: ["SwiftUIMDEditorCore", "SwiftUIMDCore"]),
    .target(name: "SwiftUIMDHighlight", dependencies: [
        "SwiftUIMDCore",
        .product(name: "SwiftHighlight", package: "Swift-Highlight", condition: .when(traits: ["Highlighting"])),
    ]),
    .testTarget(name: "SwiftUIMDHighlightTests", dependencies: ["SwiftUIMDHighlight", "SwiftUIMDCore"]),
    .target(name: "SwiftUIMDDocumentStyles", dependencies: [
        "SwiftUIMDCore",
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
    ]),
    .testTarget(name: "SwiftUIMDDocumentStylesTests", dependencies: [
        "SwiftUIMDDocumentStyles", "SwiftUIMDCore",
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
    ]),

    // MARK: Engine
    // Portable semantic core: source bytes, one parse, ordered occurrences,
    // block identities, artifact plans and provider contracts. No IO, no UI.
    .target(name: "MarkdownSemantics", dependencies: [
        "SwiftMD", gfm, .product(name: "YAML", package: "Swift-YAML"), .product(name: "JSON", package: "Swift-JSON"),
    ]),
    // Frozen builds, writers and atomic publication for the CLI and API.
    .target(name: "MarkdownArtifacts", dependencies: ["MarkdownSemantics", "SwiftMD", gfm]),
    .target(name: "MarkdownCompiler", dependencies: [
        "MarkdownArtifacts", "MarkdownSemantics", "SwiftMD", "SwiftMDHTML", "SwiftMDText", "SwiftMDEPUB", "SwiftMDTypst", "SwiftMDDOCX",
        "SwiftMDODT",
        // The theme of HTML and EPUB pages; Foundation only.
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
    ]),
    // Interactive path: streaming, revisions, edits, lazy block plans.
    .target(name: "MarkdownSession", dependencies: ["MarkdownSemantics", "SwiftUIMDCore"]),
    // The block editor core over a session: session identities, original bytes.
    .target(name: "MarkdownSessionEditing", dependencies: ["MarkdownSession", "SwiftUIMDEditorCore"]),
    // Real math provider: Swift Math Engine's portable MathML engine.
    .target(name: "MarkdownEngineMath", dependencies: [
        "MarkdownSemantics", "SwiftMDTypst",
        .product(name: "SwiftMathML", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
        .product(name: "SwiftMathTypst", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
        .product(name: "SwiftMathOMML", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
    ]),
    // Finds the words of code for exported documents: Swift-Highlight.
    .target(name: "MarkdownEngineHighlight", dependencies: [
        "SwiftMD", "SwiftUIMDCore",
        .product(name: "SwiftHighlight", package: "Swift-Highlight", condition: .when(traits: ["Highlighting"])),
    ]),
    // The style of a theme's diagrams, for the native views and for exported documents.
    .target(name: "MarkdownDiagramStyle", dependencies: [
        "SwiftUIMDCore", "SwiftUIMDDocumentStyles",
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
        .product(name: "Diagrams", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
    ]),
    // Real diagram provider: an injected Diagram Engine runtime; reports missing backends.
    .target(name: "MarkdownEngineDiagrams", dependencies: [
        "MarkdownSemantics", "MarkdownDiagramStyle", "SwiftUIMDCore",
        .product(name: "Diagrams", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
        .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
    ]),
    // Real PDF typesetter: Swift-Typst's embedded Typst compiler over the Typst target.
    .target(name: "MarkdownEnginePDF", dependencies: [
        "MarkdownCompiler",
        // Swift-Typst's prebuilt bridge has no iOS or visionOS simulator slice that
        // Xcode resolves for this graph; the PDF target is a host feature (CLI, macOS app).
        .product(
            name: "SwiftTypst", package: "Swift-Typst", condition: .when(platforms: [.macOS, .linux], traits: ["PDF"])),
    ]),
    // Commands, options, help, completions and exit status as data; no document code.
    .target(name: "MarkdownCommandLine"),
    .executableTarget(name: "swift-markdown", dependencies: ["MarkdownCLI"]),
    .executableTarget(name: "mdc", dependencies: ["MarkdownCLI"]),
    .target(name: "MarkdownCLI", dependencies: [
        "MarkdownCommandLine",
        "MarkdownSemantics", "MarkdownCompiler", "MarkdownSession", "MarkdownEngineMath", "MarkdownEngineDiagrams",
        "MarkdownEnginePDF", "SwiftMDTypst",
        .product(name: "DiagramEngines", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
    ]),
    .testTarget(name: "MarkdownEngineTests", dependencies: [
        "MarkdownSemantics", "MarkdownCompiler", "MarkdownSession", "MarkdownEngineMath", "MarkdownEngineDiagrams",
        "MarkdownEngineHighlight", "MarkdownEnginePDF", "MarkdownSessionEditing", "SwiftUIMDEditorCore",
        "MarkdownCommandLine", "MarkdownCLI",
        "SwiftMD", "SwiftUIMDCore", "SwiftUIMDDocumentStyles", "SwiftMDTestSupport", gfm,
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
        .product(name: "Diagrams", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
        .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
        .product(name: "SwiftMathML", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
        .product(name: "SwiftMathTypst", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
    ]),
]

// SwiftPM resolves the manifest on the host. Apple SDK consumers use the
// native products; Linux builds and tests the portable graph.
#if os(macOS)
products += [
    .library(name: "SwiftUIMD", targets: ["SwiftUIMD"]),
    .library(name: "SwiftUIMDDiagrams", targets: ["SwiftUIMDDiagrams"]),
    .library(name: "SwiftUIMDMath", targets: ["SwiftUIMDMath"]),
    .executable(name: "SwiftUIMDSpecimen", targets: ["SwiftUIMDSpecimen"]),
    .library(name: "SwiftUIMDEditor", targets: ["SwiftUIMDEditor"]),
]
targets += [
    .target(name: "SwiftUIMD", dependencies: ["SwiftUIMDCore", gfm]),
    // SwiftUI-MD PR 61: diagrams take on the document style (DiagramDocumentStyle).
    .target(name: "SwiftUIMDDiagrams", dependencies: [
        "SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDDocumentStyles", "MarkdownDiagramStyle",
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
        .product(name: "Diagrams", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
        .product(name: "DiagramEngines", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
    ]),
    .target(name: "SwiftUIMDMath", dependencies: [
        "SwiftUIMD", "SwiftUIMDCore",
        .product(name: "SwiftMathNative", package: "Swift-Math-Engine", condition: .when(traits: ["Math"])),
    ]),
    .testTarget(name: "SwiftUIMDMathTests", dependencies: ["SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDMath"]),
    .testTarget(name: "SwiftUIMDHighlightNativeTests", dependencies: ["SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDHighlight"]),
    .executableTarget(name: "SwiftUIMDSpecimen", dependencies: ["SwiftUIMD", "SwiftUIMDCore"]),
    .target(name: "SwiftUIMDEditor", dependencies: ["SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDEditorCore"]),
    .testTarget(name: "SwiftUIMDTests", dependencies: ["SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDEditor"]),
    .testTarget(name: "SwiftUIMDDiagramsTests", dependencies: [
        "SwiftUIMD", "SwiftUIMDCore", "SwiftUIMDDiagrams", "SwiftUIMDDocumentStyles",
        "MarkdownArtifacts", "MarkdownEngineDiagrams", "MarkdownSemantics",
        .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
        .product(name: "Diagrams", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
        .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
        .product(name: "DiagramEngines", package: "Swift-Diagram-Engine", condition: .when(traits: ["Diagrams"])),
    ]),
]
#endif

let package = Package(
    name: "Swift-Markdown-Engine",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: products,
    traits: [
        .default(enabledTraits: ["Diagrams", "Math", "Highlighting", "PDF"]),
        .trait(
            name: "Diagrams",
            description: "Diagram artwork from Swift-Diagram-Engine (Mermaid, Vega-Lite, ECharts, AntV G2, Graphviz, PlantUML): SwiftUIMDDiagrams and MarkdownEngineDiagrams."),
        .trait(name: "Math", description: "SwiftUIMDMath: native math artwork with Swift Math Engine."),
        .trait(name: "Highlighting", description: "SwiftUIMDHighlight and MarkdownEngineHighlight: code highlighting with Swift-Highlight."),
        .trait(
            name: "PDF",
            description: "MarkdownEnginePDF: the PDF target, typeset with Swift-Typst's embedded Typst compiler (prebuilt Rust bridge)."),
    ],
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v6]
)
