// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDODT

private func odt(_ markdown: String) throws -> WriterOutput<Data> {
    try ODTWriter().write(try SemanticDocument(markdown: markdown), title: "Test")
}

private let markdown = """
    # Kopf

    [hoch](#kopf) [weg](#fehlt) [web](<https://e.org/a b>)

    3000000000. groß

    1. Punkt

       | a | b |
       | - | - |
       | Zelle | 2 |

       weiter
    2. zwei
       - innen

         | c |
         | - |
         | tief |

    Notiz[^a] und[^b].

    [^a]: Erste[^b] und[^a].

    [^b]: Zweite.
    """

@Test func nestedNotesTablesInListsAndLinks() throws {
    let output = try odt(markdown)
    let content = TestSupport.text(output.value, "content.xml") ?? ""
    #expect(TestSupport.isWellFormedXML(Data(content.utf8)))
    #expect(content.components(separatedBy: "<text:note ").count == 2, "notes nest: \(content)")
    #expect(content.contains("xlink:href=\"#kopf\""))
    #expect(!content.contains("xlink:href=\"#fehlt\""))
    #expect(content.contains("xlink:href=\"https://e.org/a%20b\""))
    #expect(content.contains("</text:list><table:table "))
    #expect(content.contains("text:continue-numbering=\"true\"><text:list-header><text:p"))
    guard let html = try TestSupport.libreOfficeHTML(output.value, extension: "odt") else { return }
    for expected in ["Zelle", "Zweite.", "Punkt", "weiter", "tief", "innen"] {
        #expect(html.contains(expected), "LibreOffice text lacks \(expected): \(html)")
    }
}

@Test func emptyAnchorsWriteNoBookmark() throws {
    let content = TestSupport.text(try odt("# ***\n\n#\n").value, "content.xml") ?? ""
    #expect(!content.contains("text:name=\"\""))
}
