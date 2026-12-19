// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import Synchronization

/// The pilot input and its expected values (Examples/Pilot*).
enum Pilot {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static var bytes: [UInt8] {
        Array(try! Data(contentsOf: root.appendingPathComponent("Examples/Pilot.md")))
    }

    struct Expected: Decodable {
        struct Edit: Decodable {
            let range: [Int]
            let replacement: String
            let resultSHA256: String
        }
        let profile: String
        let sha256: String
        let splitBeforeBytes: [Int]
        let inlineMath: [[Int]]
        let displayMath: [[Int]]
        let literalInCode: [Int]
        let diagrams: [String]
        let edit: Edit
    }

    static var expected: Expected {
        let data = try! Data(contentsOf: root.appendingPathComponent("Examples/Pilot.expected.json"))
        return try! JSONDecoder().decode(Expected.self, from: data)
    }

    /// A variant of the LF bytes and the mapping of LF offsets into it.
    struct Variant: CustomStringConvertible, Sendable {
        let name: String
        let bytes: [UInt8]
        let map: @Sendable (Int) -> Int
        var description: String { name }
    }

    static var variants: [Variant] {
        let lf = bytes
        let newlineOffsets = lf.indices.filter { lf[$0] == 0x0A }
        @Sendable func crlfShift(_ offset: Int) -> Int { newlineOffsets.prefix { $0 < offset }.count }
        var crlf: [UInt8] = []
        for byte in lf {
            if byte == 0x0A { crlf.append(0x0D) }
            crlf.append(byte)
        }
        return [
            Variant(name: "LF", bytes: lf, map: { $0 }),
            Variant(name: "CRLF", bytes: crlf, map: { $0 + crlfShift($0) }),
            Variant(name: "BOM+LF", bytes: [0xEF, 0xBB, 0xBF] + lf, map: { $0 + 3 }),
            Variant(name: "BOM+CRLF", bytes: [0xEF, 0xBB, 0xBF] + crlf, map: { $0 + 3 + crlfShift($0) }),
        ]
    }
}

/// Deterministic diagram renderer. A test double, and labelled as one.
struct DiagramDouble: ArtifactProvider {
    var identity: ProviderIdentity { ProviderIdentity(name: "DiagramDouble", version: "1", isTestDouble: true) }
    var formats: [String] { ["image/svg+xml"] }
    var layoutDependencies: Set<LayoutDependency> { [.width, .theme] }
    func accepts(_ kind: Occurrence.Kind) -> Bool {
        if case .diagram = kind { return true }
        return false
    }
    func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        let width = job.parameters.width ?? 400
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"40\">"
            + "<desc>\(job.kind.name)</desc></svg>"
        return RenderedArtifact(
            data: Array(svg.utf8), format: "image/svg+xml", size: (width, 40), provider: identity)
    }
}

/// Deterministic math renderer that records each job. A test double.
final class MathDouble: ArtifactProvider, Sendable {
    let jobs = Mutex<[String]>([])
    var identity: ProviderIdentity { ProviderIdentity(name: "MathDouble", version: "1", isTestDouble: true) }
    var formats: [String] { ["application/mathml+xml"] }
    var layoutDependencies: Set<LayoutDependency> { [] }
    func accepts(_ kind: Occurrence.Kind) -> Bool { kind == .inlineMath || kind == .displayMath }
    func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        jobs.withLock { $0.append(job.input) }
        return RenderedArtifact(
            data: Array("<math><mtext>\(job.input)</mtext></math>".utf8), format: "application/mathml+xml",
            provider: identity)
    }
}
