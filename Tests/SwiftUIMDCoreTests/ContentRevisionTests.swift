// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

// NR10.5 R2a: the prepared revision is derived from the exact input.

private func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

@Test func nr105SHA256MatchesTheStandardVectors() {
    #expect(hex(SHA256Digest.hash(Array("".utf8))) ==
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    #expect(hex(SHA256Digest.hash(Array("abc".utf8))) ==
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    #expect(hex(SHA256Digest.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))) ==
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    // Block boundaries: 55, 56, 63, 64 and 65 bytes take different padding paths.
    #expect(hex(SHA256Digest.hash([UInt8](repeating: 0x61, count: 64))) ==
        "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb")
    #expect(hex(SHA256Digest.hash([UInt8](repeating: 0x61, count: 1_000_000))) ==
        "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    for count in [55, 56, 63, 65, 119, 120] {
        #expect(SHA256Digest.hash([UInt8](repeating: 0x61, count: count)).count == 32)
    }
}

// Performance review P1-4: the platform SHA-256 (CryptoKit on Apple) and
// the portable implementation give identical digests.
@Test func portableSHA256AgreesWithThePlatformDigest() {
    #expect(hex(SHA256Digest.portableHash(Array("abc".utf8))) ==
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    for count in [0, 1, 55, 56, 63, 64, 65, 119, 120, 128, 1_000, 65_537] {
        let message = (0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }
        #expect(SHA256Digest.portableHash(message) == SHA256Digest.hash(message))
    }
}

@Test func nr105IdenticalInputGivesTheIdenticalRevision() throws {
    let source = "# Title\n\nSame $x$ text.\n\n```mermaid\ngraph LR\nA --> B\n```\n"
    let a = try MarkdownPreparer().prepare(source, mathRecognition: .enabled)
    let b = try MarkdownPreparer().prepare(source, mathRecognition: .enabled)
    #expect(a.revision == b.revision)
    #expect(a.blocks.map(\.id) == b.blocks.map(\.id))
    // Preparing the same existing parse twice gives the same revision.
    let parsed = try MarkdownEngine().parseRecognizingMath(source)
    #expect(try MarkdownPreparer().prepare(parsed: parsed).revision ==
        MarkdownPreparer().prepare(parsed: parsed).revision)
    // Version 8 (custom) UUID with the RFC variant.
    let bytes = withUnsafeBytes(of: a.revision.uuid) { Array($0) }
    #expect(bytes[6] >> 4 == 8)
    #expect(bytes[8] >> 6 == 0b10)
}

@Test func nr105EveryInputThatChangesTheResultChangesTheRevision() throws {
    let preparer = MarkdownPreparer()
    let base = try preparer.prepare("a $x$ b\n")
    let revisions = [
        base.revision,
        // Exact bytes, never canonical Unicode equality.
        try preparer.prepare("caf\u{00e9}\n").revision,
        try preparer.prepare("cafe\u{0301}\n").revision,
        try preparer.prepare("a $x$ b \n").revision,
        // Configuration: extensions, options, width.
        try preparer.prepare("a $x$ b\n", configuration: .init(extensions: [])).revision,
        try preparer.prepare("a $x$ b\n", configuration: .init(options: [.hardBreaks])).revision,
        try preparer.prepare("a $x$ b\n", configuration: .init(width: 20)).revision,
        // Math recognition profile.
        try preparer.prepare("a $x$ b\n", mathRecognition: .enabled).revision,
        try preparer.prepare("a $x$ b\n", mathRecognition: .enabledIncludingTableCells).revision,
    ]
    #expect(Set(revisions).count == revisions.count)
}

@Test func nr105RevisionFieldsAreLengthDelimited() {
    // Moving a byte across a field boundary must change the digest input.
    var a = ContentRevisionEncoder()
    a.append(bytes: Array("ab".utf8)); a.append(bytes: Array("c".utf8))
    var b = ContentRevisionEncoder()
    b.append(bytes: Array("a".utf8)); b.append(bytes: Array("bc".utf8))
    #expect(a.revision != b.revision)
    var c = ContentRevisionEncoder()
    c.append(optional: nil as Int?)
    var d = ContentRevisionEncoder()
    d.append(optional: 0 as Int?)
    #expect(c.revision != d.revision)
}
