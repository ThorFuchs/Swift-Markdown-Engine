// SPDX-License-Identifier: Apache-2.0
// 0.2.0 (P0-8): compiled only with the `Math` package trait (on by default).
#if Math
import Foundation
import SwiftMathNative
import SwiftUIMD
import SwiftUIMDCore

public enum SwiftMathEngineProviderError: Error, Equatable, Sendable {
    /// Mermaid stays in the rich adapter; this provider owns only math.
    case unsupportedKind(SpecialContentKind)
    /// The engine refused the formula at the named stage.
    case engineRefused(stage: String, message: String)
    /// The engine returned no PDF viewport for a PDF request.
    case missingGeometry
}

public struct SwiftMathEngineStatistics: Sendable, Equatable {
    public let hits: Int
    public let producerCalls: Int
    public let retainedEntries: Int
    public let retainedPDFBytes: Int
}

/// NR07C/NR10.4: native math artwork and metrics from Swift Math Engine 1.0
/// (its single public TeX source profile, STIX Two OpenType PDF output). Markdown math
/// recognition stays in SwiftGFM. The engine receives only the typed formula
/// literal, the macros earlier formulas of the document define, mode, point
/// size and appearance colour.
@MainActor
public final class SwiftMathEngineProvider: NativeRichArtifactProvider {
    public nonisolated static let revision =
        "swift-math-engine-1.0/tex-stix-two-pdf-1"

    private struct Entry {
        let key: RichArtifactRequest
        let value: NativeRichPDF
    }
    private struct Output: Sendable {
        let pdf: Data
        let width: Double
        let height: Double
        let baseline: Double
    }

    /// The macros after a run of defining formulas.
    private struct Macros: Sendable {
        let definitions: [String]
        let values: [String: String]
    }

    private static let maximumEntries = 16
    private static let maximumBytes = 16 * 1024 * 1024
    private let engine = FormulaRenderer(fontResources: .packaged)
    private var cache: [Entry] = []
    private var bytes = 0
    private var hits = 0
    private var calls = 0
    private var macros = Macros(definitions: [], values: [:])

    public init() {}

    /// 0.2.0 (P0-2): equal revisions render equal requests identically, so
    /// the views share results across provider instances.
    public nonisolated var artworkIdentity: String? { Self.revision }

    /// 0.2.0 (P0-7): the request's ink (the role foreground), or the
    /// appearance default.
    nonisolated static func ink(_ request: RichArtifactRequest) -> RGBAColor {
        let rgb = request.foreground?.rgb ?? (request.appearance == .dark ? 0xFFFFFF : 0x000000)
        return RGBAColor(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }

    /// Reads defining formulas in document order, continuing after those
    /// `known` already covers. A formula that fails keeps what it defined
    /// before the error, as in the document compiler.
    private nonisolated static func macros(after definitions: [String], known: Macros, engine: FormulaRenderer) -> Macros {
        guard definitions != known.definitions else { return known }
        let continues = definitions.starts(with: known.definitions)
        var values = continues ? known.values : [:]
        for tex in definitions.dropFirst(continues ? known.definitions.count : 0) {
            let request = RenderRequest(tex: tex, mode: .display, output: .presentationMathML(),
                options: RenderOptions(macros: values, throwOnError: false))
            if let result = try? engine.render(request) { values = result.macros }
        }
        return Macros(definitions: definitions, values: values)
    }

    public func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        try Task.checkCancellation()
        let mode: MathMode
        switch request.content.kind {
        case .mathInline: mode = .inline
        case .mathDisplay: mode = .display
        default: throw SwiftMathEngineProviderError.unsupportedKind(request.content.kind)
        }
        if let index = cache.firstIndex(where: { $0.key == request }) {
            let entry = cache.remove(at: index)
            cache.append(entry)
            hits += 1
            return entry.value
        }
        calls += 1
        let engine = self.engine
        let known = macros
        // The engine is synchronous and keeps its native resources on the
        // calling thread: one detached task per render, cancellation forwarded.
        let work = Task.detached(priority: .userInitiated) { () throws -> (output: Output, macros: Macros) in
            let macros = Self.macros(after: request.mathDefinitions, known: known, engine: engine)
            func headless(padding: Double) -> RenderRequest {
                RenderRequest(tex: request.content.source, mode: mode, output: .pdf(.stixTwo),
                    pointSize: request.mathPointSize, padding: padding,
                    // 0.2.0 (P0-7): the role's ink from the style.
                    foreground: Self.ink(request),
                    background: .clear, options: RenderOptions(macros: macros.values))
            }
            let result: RenderResult
            do {
                result = try engine.render(headless(padding: 0))
            } catch let failure as FormulaFailure {
                // A formula that only defines macros draws nothing, and the
                // engine refuses an empty page. It becomes one clear point.
                if failure.stage != .request, failure.stage != .source,
                   let empty = try? engine.render(headless(padding: 0.5)), let viewport = empty.viewport,
                   viewport.width <= 1 || viewport.height <= 1 {
                    return (Output(pdf: empty.data, width: viewport.width, height: viewport.height,
                                   baseline: viewport.baselineY), macros)
                }
                throw SwiftMathEngineProviderError.engineRefused(stage: failure.stage.rawValue,
                    message: String(failure.message.prefix(500)))
            }
            guard let viewport = result.viewport else { throw SwiftMathEngineProviderError.missingGeometry }
            return (Output(pdf: result.data, width: viewport.width, height: viewport.height,
                           baseline: viewport.baselineY), macros)
        }
        let (output, macros) = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
        try Task.checkCancellation()
        // Formulas before the first definition do not drop what is known.
        if !macros.definitions.isEmpty { self.macros = macros }
        let value = try NativeRichPDF(request: request, pdf: output.pdf, width: output.width,
                                      height: output.height, baseline: output.baseline)
        if let existing = cache.firstIndex(where: { $0.key == request }) {
            bytes -= cache.remove(at: existing).value.pdf.count
        }
        while !cache.isEmpty && (cache.count >= Self.maximumEntries
                                 || bytes + value.pdf.count > Self.maximumBytes) {
            bytes -= cache.removeFirst().value.pdf.count
        }
        cache.append(.init(key: request, value: value))
        bytes += value.pdf.count
        return value
    }

    public func statistics() -> SwiftMathEngineStatistics {
        .init(hits: hits, producerCalls: calls, retainedEntries: cache.count, retainedPDFBytes: bytes)
    }
}

extension MarkdownArtworkEngineRegistration {
    /// NR10.5 R4: Swift Math Engine for typed inline and display formulas.
    /// The engine host creates the provider only when a document first
    /// contains a formula, and shares it across documents and views.
    public static let swiftMathEngine = MarkdownArtworkEngineRegistration(
        identity: SwiftMathEngineProvider.revision, kinds: [.mathInline, .mathDisplay],
        concurrencyLimit: 2) { SwiftMathEngineProvider() }!
}
#endif
