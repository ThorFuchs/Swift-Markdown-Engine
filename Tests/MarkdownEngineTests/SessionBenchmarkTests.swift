// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import MarkdownSession
import SwiftGFM
import SwiftMD
import Testing

// Release benchmark of one session edit (#11), split into its phases.
// Opt in with ENGINE_BENCHMARK=1 and run in release:
//
//     ENGINE_BENCHMARK=1 swift test -c release --filter SessionBenchmarkTests
//
// Prints one line per document and phase: min, median and p90 over the
// repetitions, plus peak resident memory where /proc reports it. Nothing
// here asserts a latency; the record goes into the PR.

private let enabled = ProcessInfo.processInfo.environment["ENGINE_BENCHMARK"] == "1"
private let repetitions = Int(ProcessInfo.processInfo.environment["ENGINE_BENCHMARK_REPETITIONS"] ?? "") ?? 15

private struct Samples {
    var values: [String: [Double]] = [:]
    var order: [String] = []
    mutating func add(_ phase: String, _ duration: Duration) {
        if values[phase] == nil { order.append(phase) }
        values[phase, default: []].append(milliseconds(duration))
    }
    func report(_ label: String) -> String {
        order.map { phase in
            let sorted = values[phase]!.sorted()
            let median = sorted[sorted.count / 2]
            let p90 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.9))]
            return String(format: "%@ %@: min %.2f median %.2f p90 %.2f ms", label, phase, sorted[0], median, p90)
        }.joined(separator: "\n")
    }
}

private func peakResidentKilobytes() -> Int? {
    guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return nil }
    for line in status.split(separator: "\n") where line.hasPrefix("VmHWM:") {
        return Int(line.split(separator: " ").dropFirst().first ?? "")
    }
    return nil
}

@Suite(.enabled(if: enabled), .serialized) struct SessionBenchmarkTests {
    @Test(arguments: [20_000, 2_000_000]) func textEditPhases(bytes: Int) async throws {
        let text = syntheticBook(bytes: bytes)
        let clock = ContinuousClock()
        let math = MathDouble()
        let session = MarkdownSession(providers: [math])
        try await session.open(SourceText(text))
        let parameters = await session.parameters
        var samples = Samples()
        var profile = session.profile
        profile.configuration.options.insert(.sourcePositions)
        for repetition in 0..<repetitions {
            let before = try #require(await session.snapshot)
            let middle = before.blocks[before.blocks.count / 2]
            let at = middle.span.upperBound
            let replacement = " Edit \(repetition)."

            // Phases measured outside the session on the same bytes.
            var bytes = before.source.bytes
            var source: SourceText!
            samples.add("source", clock.measure {
                bytes.replaceSubrange(at..<at, with: Array(replacement.utf8))
                source = try! SourceText(bytes: bytes)
            })
            var parsed: MarkdownDocument!
            samples.add("parse", try clock.measure { parsed = try profile.parse(source.parserText) })
            samples.add("projection", try clock.measure {
                _ = try SemanticDocument(parsed, options: session.options.projection)
            })
            var snapshot: DocumentSnapshot!
            let read = try clock.measure {
                snapshot = try DocumentSnapshot.read(
                    source, revision: DocumentRevision(1_000 + repetition), profile: session.profile,
                    options: session.options, previous: before)
            }
            samples.add("read (parse+projection+reader)", read)
            let digestBytes = Array(source.parserText.utf8)
            samples.add("hash every block (reference)", clock.measure {
                for block in snapshot.blocks {
                    let range = block.span  // LF without BOM: original and parser offsets agree
                    _ = ContentDigest.sha256Hex(fields: [
                        block.kind.rawValue,
                        String(decoding: digestBytes[min(range.lowerBound, digestBytes.count)..<min(range.upperBound, digestBytes.count)], as: UTF8.self),
                    ])
                }
            })
            samples.add("plan", clock.measure {
                _ = ArtifactPlan.make(snapshot, providers: [math], parameters: parameters)
            })

            // The session's own commit of the same edit.
            var delta: BlockDelta!
            samples.add("session apply", try await clock.measure {
                delta = try await session.apply(SourceEdit(base: before.revision, range: at..<at, replacement: replacement))
            })
            #expect(delta.changed == [middle.id])
        }
        let blocks = try #require(await session.snapshot).blocks.count
        print("benchmark \(bytes) bytes, \(blocks) blocks, \(repetitions) repetitions, "
            + "session counters \(session.counters.summary), "
            + "peak RSS \(peakResidentKilobytes().map { "\($0) kB" } ?? "n/a")")
        print(samples.report("benchmark \(bytes)"))
    }
}
