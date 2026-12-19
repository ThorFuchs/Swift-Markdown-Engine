import Foundation
import SwiftMD
import SwiftMDHTML
import SwiftMDTestSupport
import Testing

@testable import SwiftMDExport

@Test func storedInventoryChecksBothHeadersPayloadAndCRC() throws {
    let parts = [("main.typ", Data("Grüße 🦊".utf8)), ("theme.typ", Data("theme".utf8)), ("empty", Data())]
    let archive = try StoredZIPArchive.encode(parts.map { (name: $0.0, data: $0.1) })
    let inventory = try GeneratedArchiveInventory.inspect(archive, kind: .storedZIP)
    #expect(inventory.entries.map(\.name) == parts.map(\.0))
    #expect(inventory.entries.map(\.byteCount) == parts.map { $0.1.count })
    #expect(inventory.validation.contains("CRC-32"))
    var changed = archive
    changed[30 + parts[0].0.utf8.count] ^= 0xff
    #expect(throws: GeneratedArchiveInventory.Failure.invalid) {
        try GeneratedArchiveInventory.inspect(changed, kind: .storedZIP)
    }
    changed = archive
    let directory = try #require(changed.range(of: Data([0x50, 0x4b, 0x01, 0x02])))
    changed[directory.lowerBound + 42] = 1
    #expect(throws: GeneratedArchiveInventory.Failure.invalid) {
        try GeneratedArchiveInventory.inspect(changed, kind: .storedZIP)
    }
    for length in [0, 1, 21, archive.count - 1] {
        #expect(throws: (any Error).self) {
            try GeneratedArchiveInventory.inspect(Data(archive.prefix(length)), kind: .storedZIP)
        }
    }
}

@Test func webArchiveInventoriesReadTheHTMLWritersContainers() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "a.png"))
    let document = try SemanticDocument(markdown: "# Grüße 🦊\n\n![a](a.png)\n")
    let containers: [(HTMLContainer, GeneratedArchiveKind)] = [
        (.webArchive, .webArchive), (.mhtml, .mhtml), (.warc, .warc),
    ]
    for (container, kind) in containers {
        let bytes = try HTMLWriter().page(document, title: "T", artifacts: artifacts, container: container).value
        let inventory = try GeneratedArchiveInventory.inspect(bytes, kind: kind)
        #expect(inventory.entries.suffix(2).map(\.name) == ["index.html", "assets/image-0001.png"])
        #expect(inventory.entries.last?.byteCount == TestSupport.png.count)
        #expect(inventory.entries.last?.mediaType == "image/png")
        #expect(throws: (any Error).self) {
            try GeneratedArchiveInventory.inspect(Data(bytes.dropLast()), kind: kind)
        }
    }
}
