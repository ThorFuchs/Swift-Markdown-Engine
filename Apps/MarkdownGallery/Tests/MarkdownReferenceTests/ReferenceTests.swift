// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownReference
import MarkdownSemantics
import SwiftUIMDCore
import Testing

private let reference = try! Reference.bundled()

@Suite struct ContentTests {
    @Test func everyEntryIsComplete() {
        let ids = reference.entries.map(\.id)
        #expect(Set(ids).count == ids.count)
        for entry in reference.entries {
            #expect(!entry.examples.isEmpty && !entry.summary.isEmpty && !entry.syntax.isEmpty, "\(entry.id)")
            for example in entry.examples { #expect(!example.source.isEmpty, "\(example.id)") }
            for related in entry.related {
                #expect(related != entry.id && ids.contains(related), "\(entry.id) names \(related)")
            }
            #expect(reference.chapter(of: entry.id) != nil)
        }
    }

    @Test func noExampleFileIsLeftOver() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Sources/MarkdownReference/Resources/Reference/examples").standardizedFileURL
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(files) == Set(reference.entries.flatMap(\.examples).map { $0.id + ".md" }))
    }

    @Test func theOriginFitsTheSupport() {
        for entry in reference.entries {
            let others = Program.allCases.filter { $0 != .engine }.map { entry.support(in: $0).level }
            switch entry.origin {
            case .commonmark, .gfm: #expect(!others.contains(.no), "\(entry.id)")
            case .common: #expect(others.filter { $0 != .no }.count >= 1, "\(entry.id)")
            case .here: #expect(!others.contains(.yes), "\(entry.id)")
            case .dialect:
                #expect(others.contains { $0 != .no } && entry.support(in: .engine).level == .no, "\(entry.id)")
            }
        }
    }

    @Test func picturesComeWithTheReference() {
        for name in Reference.images { #expect(Reference.image(at: name) != nil) }
        #expect(Reference.image(at: "../reference.json") == nil)
        #expect(Reference.image(at: "https://example.org/a.png") == nil)
    }
}

@Suite struct SearchTests {
    @Test(arguments: [
        ("bold", "emphasis"), ("**", "emphasis"), ("checkbox", "tasks"), ("[^", "footnotes"), ("table", "tables"),
        ("line break", "paragraphs"), ("picture", "images"), ("callout", "alerts"), ("$", "math-inline"),
        ("CODE", "code-spans"), ("todo", "tasks"),
    ])
    func finds(_ text: String, first: String) {
        #expect(reference.search(text).first?.id == first)
    }

    @Test func emptyAndUnknown() {
        #expect(reference.search("  ").count == reference.entries.count)
        #expect(reference.search("zeppelin").isEmpty)
    }
}

/// Reads every example the way the app does and looks at what the engine made of it.
@Suite struct ParsingTests {
    /// What each entry has to contain in each of its examples, by a word from ``kinds(of:)``.
    static let expected: [String: Set<String>] = [
        "paragraphs": ["paragraph"], "headings": ["heading"], "emphasis": ["paragraph"],
        "strikethrough": ["strikethrough"], "code-spans": ["code"], "escapes": ["paragraph"],
        "entities": ["paragraph"], "links": ["link"], "reference-links": ["link"], "autolinks": ["link"],
        "bare-links": ["link"], "heading-links": ["link", "heading"], "images": ["image"], "bullets": ["list"],
        "numbers": ["list"], "nested-lists": ["list"], "tasks": ["task"], "quotes": ["quote"], "alerts": ["alert"],
        "fenced-code": ["fence"], "indented-code": ["indented"], "tables": ["table"], "rules": ["rule"],
        "html": ["html"], "comments": ["html"], "footnotes": ["footnote"], "front-matter": ["fields"],
        "math-inline": ["formula"], "math-display": ["display"], "math-fence": ["display"], "mermaid": ["diagram"],
        "plantuml": ["diagram"], "graphviz": ["diagram"], "vega-lite": ["diagram"], "echarts": ["diagram"],
        // Other dialects stay ordinary text.
        "highlight": ["paragraph"], "sub-superscript": ["paragraph"], "definition-lists": ["paragraph"],
        "emoji": ["paragraph"], "wiki-links": ["paragraph"], "heading-ids": ["heading"],
        "inline-footnotes": ["paragraph"], "table-of-contents": ["paragraph"],
    ]

    @Test func everyExampleShowsItsEntry() throws {
        #expect(Set(Self.expected.keys) == Set(reference.entries.map(\.id)))
        for entry in reference.entries {
            for example in entry.examples {
                let found = try kinds(of: example.source)
                let missing = Self.expected[entry.id, default: []].subtracting(found)
                #expect(missing.isEmpty, "\(example.id): \(missing) not in \(found)")
            }
        }
    }

    /// The words that a dialect needs are still there, marks included.
    @Test(arguments: [
        ("highlight-1", "==important=="), ("sub-superscript-1", "m^2^"), ("definition-lists-1", ": Flour"),
        ("emoji-1", ":bread:"), ("wiki-links-1", "[[Sourdough]]"), ("heading-ids-1", "{#storage}"),
        ("inline-footnotes-1", "^[Wrapped"), ("table-of-contents-1", "[[TOC]]"),
    ])
    func dialectsStayText(_ id: String, _ text: String) throws {
        let example = try #require(reference.entries.flatMap(\.examples).first { $0.id == id })
        let shown = try plainText(of: example.source)
        #expect(shown.contains(text), "\(shown)")
    }

    /// The pitfalls name what really happens.
    /// The editor beside a result shows about 48 characters of a line.
    @Test func linesFitTheEditor() throws {
        for example in try Reference.bundled().entries.flatMap(\.examples) {
            for line in example.source.split(separator: "\n") where !line.contains("$schema") {
                #expect(line.count <= 48, "\(example.id): \(line)")
            }
        }
    }

    @Test func pitfallsAreTrue() throws {
        #expect(try kinds(of: "#Heading").contains("heading") == false)
        #expect(try plainText(of: "** bold **").contains("**"))
        #expect(try kinds(of: "[text] (https://example.org/a)").contains("image") == false)
        #expect(try kinds(of: "- [] open").contains("task") == false)
        #expect(try kinds(of: "1984. A year.").contains("list"))
        #expect(try kinds(of: "1984\\. A year.").contains("list") == false)
        #expect(try kinds(of: "Text\n---").contains("heading"))
        #expect(try kinds(of: "H~2~O").contains("strikethrough"))
        #expect(try kinds(of: "It costs $ 5 $ now.").contains("formula") == false)
    }

    @Test func linksToHeadingsHaveATarget() throws {
        let document = try ReadDocument("[a](#two-words)\n\n> # Two *words*\n\n# Two words\n\nx[^n]\n\n[^n]: # In a note\n")
        #expect(Set(document.headings.keys) == ["two-words", "two-words-1"])
        #expect(document.headings["two-words"]?.path == [1, 0])
        #expect(document.headings["two-words-1"]?.path == [2])
    }

    private func plainText(of source: String) throws -> String {
        let prepared = try ReadDocument(source).prepared
        var text = ""
        walk(prepared.blocks, block: { _ in }) { inline in
            switch inline.content {
            case .text(let value): text += value
            default: text += " "
            }
        }
        return text
    }

    private func kinds(of source: String) throws -> Set<String> {
        let document = try ReadDocument(source)
        let prepared = document.prepared
        var found: Set<String> = document.fields.isEmpty ? [] : ["fields"]
        for occurrence in document.occurrences {
            switch occurrence.kind {
            case .image: found.insert("image")
            case .diagram: found.insert("diagram")
            default: break
            }
        }
        walk(prepared.blocks) { block in
            if block.alert != nil { found.insert("alert") }
            switch block.content {
            case .paragraph: found.insert("paragraph")
            case .heading: found.insert("heading")
            case .quote: found.insert("quote")
            case .list(let list):
                found.insert("list")
                if list.items.contains(where: { $0.checked != nil }) { found.insert("task") }
            case .table: found.insert("table")
            case .code(let code):
                found.insert(code.fence == nil ? "indented" : "fence")
                if SpecialContentAdmission.standard.kind(for: code) == .mathDisplay { found.insert("display") }
            case .footnoteDefinition: found.insert("footnote")
            case .opaque(.html): found.insert("html")
            case .mathDisplay: found.insert("display")
            case .thematicBreak: found.insert("rule")
            default: break
            }
        } inline: { inline in
            if inline.traits.contains(.strikethrough) { found.insert("strikethrough") }
            if inline.link != nil { found.insert("link") }
            switch inline.content {
            case .code: found.insert("code")
            case .mathInline: found.insert("formula")
            case .opaque(.html): found.insert("html")
            default: break
            }
        }
        return found
    }

    private func walk(
        _ blocks: [PreparedBlock], block visit: (PreparedBlock) -> Void, inline visitInline: (PreparedInline) -> Void
    ) {
        for block in blocks {
            visit(block)
            switch block.content {
            case .paragraph(let content), .heading(_, let content): content.forEach(visitInline)
            case .quote(let blocks), .footnoteDefinition(_, let blocks):
                walk(blocks, block: visit, inline: visitInline)
            case .list(let list):
                for item in list.items { walk(item.blocks, block: visit, inline: visitInline) }
            case .table(let table):
                for row in table.rows { for cell in row.cells { cell.content.forEach(visitInline) } }
            default: break
            }
        }
    }
}
