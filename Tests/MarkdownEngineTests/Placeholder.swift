import Testing
import Foundation
import SwiftGFM
@testable import MarkdownSemantics

@Test func probePilotTrace() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Examples/Pilot.md")
    let source = try SourceText(bytes: Data(contentsOf: url))
    let snapshot = try DocumentSnapshot.read(source, revision: DocumentRevision(1), profile: .viewMarkdownV1)
    print(SemanticTrace.render(snapshot))
}
