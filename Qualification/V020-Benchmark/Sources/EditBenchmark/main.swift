// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore

// A ~2 MiB document of mixed blocks; one block is edited, then the whole
// document is prepared again, as View Markdown's Edit view does.
func block(_ index: Int) -> String {
    switch index % 6 {
    case 0: return "## Section \(index)"
    case 1: return "Paragraph \(index) with *emphasis*, `code`, a [link](https://example.com/\(index)) and $x_{\(index)}^2$ inline math. " + String(repeating: "Filler text. ", count: 20)
    case 2: return "- item \(index)\n- item \(index + 1)\n  - nested"
    case 3: return "```swift\nlet value\(index) = \(index)\nprint(value\(index))\n```"
    case 4: return "> Quote \(index) " + String(repeating: "quoted words ", count: 10)
    default: return "$$\n\\sum_{k=0}^{\(index)} k\n$$"
    }
}
var blocks: [String] = []
var bytes = 0
while bytes < 2 * 1024 * 1024 - 4096 {
    let value = block(blocks.count)
    blocks.append(value)
    bytes += value.utf8.count + 2
}
let source = blocks.joined(separator: "\n\n") + "\n"
var edited = blocks
edited[blocks.count / 2] += " Edited."
let editedSource = edited.joined(separator: "\n\n") + "\n"

func measure<T>(_ body: () throws -> T) rethrows -> (T, Double) {
    let start = DispatchTime.now().uptimeNanoseconds
    let value = try body()
    return (value, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
}
let preparer = MarkdownPreparer()
let (first, cold) = try measure { try preparer.prepare(source, mathRecognition: .enabled) }
let (second, edit) = try measure { try preparer.prepare(editedSource, mathRecognition: .enabled) }
let (_, display) = measure { PreparedDisplayDocument(second) }
let style = try SemanticStyleSnapshot.canonicalDefault()
let (gaps, gapTime) = try measure { try second.blocks.prefix(300).map { try second.gap(before: $0, style: style, mode: .light) } }
let kept = zip(first.blocks, second.blocks).filter { $0.contentKey == $1.contentKey }.count
print("V020_BENCH bytes=\(source.utf8.count) blocks=\(first.blocks.count)")
print("V020_BENCH prepare_cold_ms=\(String(format: "%.1f", cold)) prepare_after_edit_ms=\(String(format: "%.1f", edit)) display_projection_ms=\(String(format: "%.1f", display)) gap_300_ms=\(String(format: "%.2f", gapTime))")
print("V020_BENCH kept_block_keys=\(kept) of \(second.blocks.count) gaps=\(gaps.count)")
guard kept == second.blocks.count - 1 else {
    print("V020_BENCH FAIL: expected exactly one changed block key")
    exit(1)
}
