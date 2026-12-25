// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import MarkdownSession
import SwiftGFM
import SwiftMD
import Testing

/// Binding artifacts to their uses: the indexed lookup finds the same block
/// as a search over every block, and the work grows with the document, not
/// with its square.
@Suite struct ArtifactBindingTests {
    /// Formulas and pictures at every depth, with repeated spellings.
    static func nested(sections: Int) -> String {
        (0..<sections).map { section in
            """
            ## Section \(section) with $h_{\(section)}$

            Text $x$ and $x$ and $a_{\(section)}$.[^n\(section)]

            > Quote $x$
            >
            > > Deeper $x$ and ![p](p.png)
            >
            > - item $x$
            >
            >   more $x$

            1. one $x$
               - two $a_{\(section)}$

                 $$
                 x
                 $$
            2. three

            | A | B |
            | --- | --- |
            | $x$ | $a_{\(section)}$ |

            [^n\(section)]: Note $x$ and $n_{\(section)}$

                Second paragraph $x$


            """
        }.joined()
    }

    static func resolve(_ text: String, converters: [ArtifactConverter] = []) async throws -> ArtifactResolution {
        let snapshot = try DocumentSnapshot.read(
            SourceText(text), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        return await ArtifactResolver.resolve(snapshot, providers: [MathDouble(), DiagramDouble()], converters: converters)
    }

    /// The innermost block by definition: the first of the shortest original ranges around the use.
    static func innermost(_ span: Range<Int>, in snapshot: DocumentSnapshot) -> MarkdownByteRange? {
        var blocks: [(MarkdownByteRange, Range<Int>)] = []
        func visit(_ children: [SemanticBlock]) {
            for block in children {
                if let range = block.byteRange {
                    blocks.append((range, snapshot.source.originalRange(ofParserRange: range.lowerBound..<range.upperBound)))
                }
                switch block.content {
                case .quote(let children), .alert(_, let children): visit(children)
                case .list(_, _, let items): for item in items { visit(item.blocks) }
                default: break
                }
            }
        }
        visit(snapshot.semantic.blocks)
        for footnote in snapshot.semantic.footnotes { visit(footnote.blocks) }
        return blocks.filter { $0.1.lowerBound <= span.lowerBound && span.upperBound <= $0.1.upperBound }
            .min { $0.1.count < $1.1.count }?.0
    }

    @Test(arguments: ["nested", "nested-crlf", "Pilot.md", "Qualification.md"])
    func everyUseIsBoundInItsInnermostBlock(name: String) async throws {
        let text = switch name {
        case "nested": Self.nested(sections: 3)
        case "nested-crlf": "\u{FEFF}" + Self.nested(sections: 3).replacingOccurrences(of: "\n", with: "\r\n")
        default: try String(contentsOf: Pilot.root.appendingPathComponent("Examples/\(name)"), encoding: .utf8)
        }
        let resolution = try await Self.resolve(text)
        let (store, diagnostics) = resolution.artifactStore()
        #expect(diagnostics.isEmpty)
        var counts: [ArtifactOccurrence: Int] = [:]
        var checked = 0
        for occurrence in resolution.snapshot.occurrences where occurrence.kind.isRich {
            guard case .success(let artifact)? = resolution.result(for: occurrence.id) else { continue }
            let request: ArtifactRequest
            switch occurrence.kind {
            case .inlineMath: request = .math(tex: occurrence.payload, display: false)
            case .displayMath: request = .math(tex: occurrence.payload, display: true)
            case .diagram(let language): request = .diagram(language: language, source: occurrence.payload)
            default: continue
            }
            // A use without a position, such as a table cell's, is bound by its spelling.
            guard let span = occurrence.span else { continue }
            let block = try #require(Self.innermost(span, in: resolution.snapshot))
            let first = ArtifactOccurrence(request: request, block: block, ordinal: 0)
            let place = ArtifactOccurrence(request: request, block: block, ordinal: counts[first, default: 0])
            counts[first, default: 0] += 1
            #expect(store.artifacts(for: place).map { Array($0.data) } == [artifact.data], "\(occurrence.id)")
            checked += 1
        }
        #expect(checked > 3)
    }

    @Test func planEntriesAreFoundByKey() async throws {
        let plan = try await Self.resolve(Self.nested(sections: 4)).plan
        for entry in plan.entries { #expect(plan.entry(entry.job.key)?.occurrences == entry.occurrences) }
        #expect(plan.entries.count > 8)
    }

    /// Opt in with ENGINE_BENCHMARK=1; prints the binding time of growing documents.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ENGINE_BENCHMARK"] == "1"), arguments: [250, 1000])
    func bindingTime(sections: Int) async throws {
        let resolution = try await Self.resolve(Self.nested(sections: sections))
        let clock = ContinuousClock()
        let binding = clock.measure { _ = resolution.artifactStore() }
        print("benchmark binding sections=\(sections) occurrences=\(resolution.snapshot.occurrences.count) "
            + "artifactStore=\(binding)")
    }
}
