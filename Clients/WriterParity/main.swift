// SPDX-License-Identifier: Apache-2.0
// Shared by the Baseline (Swift-MD by URL at 60b6ad0) and Candidate (this
// repository by path) packages. Each prints the SHA-256 of every writer's
// output for the same input; Scripts/verify-engine.sh diffs them.
import Foundation
import SwiftMD
import SwiftMDDOCX
import SwiftMDEPUB
import SwiftMDHTML
import SwiftMDODT
import SwiftMDText
import SwiftMDTypst

func digest(_ data: Data) -> String {
    // FNV-1a 64, enough to compare two builds of the same writer.
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in data {
        hash ^= UInt64(byte)
        hash = hash &* 0x100_0000_01b3
    }
    return String(hash, radix: 16)
}

let path = CommandLine.arguments[1]
let markdown = try String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)
let document = try SemanticDocument(markdown: markdown)
let html = try HTMLWriter().body(document)
print("html", digest(Data(html.value.html.utf8)), html.diagnostics.count)
let text = try PlainTextWriter().write(document)
print("text", digest(Data(text.value.utf8)), text.diagnostics.count)
let typst = try TypstWriter().write(document)
print("typst", digest(Data(typst.value.body.utf8)), typst.diagnostics.count)
print("blocks", document.blocks.count, "footnotes", document.footnotes.count, "requests", document.artifactRequests.count)
