// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import Testing

/// Images the host did not admit: a preview writes the document with a
/// diagnostic at each image, strict publication leaves an existing target
/// byte-identical.
@Suite struct MediaPublicationTests {
    @Test func missingOrRefusedImagesBlockStrictAndWarnInAPreview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("media-pub-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let documentDirectory = root.appendingPathComponent("doc")
        try FileManager.default.createDirectory(
            at: documentDirectory.appendingPathComponent("img"), withIntermediateDirectories: true)
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        try Data(png).write(to: documentDirectory.appendingPathComponent("img/ok.png"))
        try Data(png).write(to: root.appendingPathComponent("outside.png"))
        let source = SourceText("![ok](img/ok.png)\n\n![missing](img/none.png)\n\n![outside](../outside.png)\n")
        let snapshot = try DocumentSnapshot.read(source, revision: DocumentRevision(1), profile: .viewMarkdownV1)
        let images = snapshot.occurrences.filter { $0.kind == .image }
        let catalog = LocalMedia.catalog(for: snapshot, in: documentDirectory)

        // Preview: written, each refused image reported at its own location.
        let preview = await Compiler.build(snapshot, request: CompilationRequest(source: source, providers: [catalog]))
        let reported = preview.blockingProblems.compactMap(\.span)
        #expect(reported == Array(images.dropFirst()).compactMap(\.span), "\(preview.diagnostics)")
        #expect(preview.diagnostics.filter { $0.severity == .error }.isEmpty)
        let previewOut = root.appendingPathComponent("preview")
        try Publisher.publish(preview, targets: [.html], to: previewOut)
        let html = try String(contentsOf: previewOut.appendingPathComponent("index.html"), encoding: .utf8)
        #expect(html.contains("missing") && html.contains("outside"))

        // Strict: refused, the existing target stays byte-identical.
        let target = root.appendingPathComponent("published")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let sentinel = Data("earlier publication\n".utf8)
        try sentinel.write(to: target.appendingPathComponent("index.html"))
        let strict = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, providers: [catalog], policy: .strict))
        #expect(throws: PublicationError.self) { try Publisher.publish(strict, targets: [.html, .epub], to: target) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path) == ["index.html"])
        #expect(try Data(contentsOf: target.appendingPathComponent("index.html")) == sentinel)
    }
}
