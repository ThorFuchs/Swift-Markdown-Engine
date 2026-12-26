// SPDX-License-Identifier: Apache-2.0
#if os(macOS) && Math
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDMath
import Testing

private func request(_ tex: String, after definitions: [String] = []) throws -> RichArtifactRequest {
    try #require(RichArtifactRequest(content: .init(kind: .mathInline, source: tex), mathDefinitions: definitions))
}

@Test @MainActor func aMacroOfAnEarlierFormulaIsDrawn() async throws {
    let provider = SwiftMathEngineProvider()
    let narrow = [#"\gdef\zz{i}"#], wide = narrow + [#"\gdef\zz{\mathbb{R}\mathbb{R}\mathbb{R}}"#]
    let first = try await provider.render(request(#"\zz"#, after: narrow))
    let second = try await provider.render(request(#"\zz"#, after: wide))
    let again = try await provider.render(request("i"))
    #expect(second.width > first.width * 2)
    #expect(first.width == again.width)
    // Definitions of one request never reach another.
    await #expect(throws: SwiftMathEngineProviderError.self) { try await provider.render(request(#"\zz"#)) }
}

@Test @MainActor func aFormulaThatOnlyDefinesDrawsNothing() async throws {
    let artwork = try await SwiftMathEngineProvider().render(request(#"\gdef\zz{\mathbb{R}}"#))
    #expect(artwork.width <= 1 && artwork.height <= 1)
}
#endif
