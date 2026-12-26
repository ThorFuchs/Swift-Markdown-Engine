// SPDX-License-Identifier: Apache-2.0
//
// Produces every output the documentation site shows from this checkout:
//
//     swift run -c release SiteGallery <repository> <output directory> [--no-native]
//
// See Docs/DOCS-SITE.md.
import Foundation
import MarkdownCompiler
import MarkdownEnginePDF
import MarkdownSemantics

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: SiteGallery <repository> <output directory> [--no-native]")
    exit(2)
}
let root = URL(fileURLWithPath: arguments[1], isDirectory: true)
let out = URL(fileURLWithPath: arguments[2], isDirectory: true)

struct Info: Encodable {
    var platform: String
    /// Whether diagrams were drawn. Their backends need an Apple platform.
    var diagrams: Bool
    var native: [String]
    var documents: [String: BuildReport]
    var wall: [String: BuildReport]
    var syntax: [String: BuildReport]
    var strict: Refusal
}
struct Refusal: Encodable {
    var source: String
    var message: String
    var files: Int
}

func load<Value: Decodable>(_ path: String) throws -> Value {
    try JSONDecoder().decode(Value.self, from: Data(contentsOf: root.appendingPathComponent(path)))
}
func source(_ path: String) throws -> SourceText {
    try SourceText(bytes: Array(Data(contentsOf: root.appendingPathComponent(path))))
}
func write(_ value: some Encodable, to name: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try (encoder.encode(value) + Data("\n".utf8)).write(to: out.appendingPathComponent(name))
}

let gallery: Gallery = try load("Docs/Site/gallery.json")
let list: SyntaxList = try load("Docs/Site/syntax.json")
let fonts = try Fonts(gallery)
let builder = Builder(gallery: gallery, fonts: fonts)
try? FileManager.default.removeItem(at: out)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
try fonts.write(to: out.appendingPathComponent("fonts"))

guard SwiftTypstPDFRenderer.isAvailable else { throw GalleryError("this build cannot typeset PDF") }

let everything: [OutputTarget] = [.html, .pdf, .epub, .typst, .docx, .odt, .latex, .text, .trace, .manifest]
let appearances: [(String, RenderAppearance)] = [("light", .light), ("dark", .dark)]

var documents: [String: BuildReport] = [:]
for document in gallery.documents {
    let theme = try SiteTheme(named: document.theme, gallery: gallery)
    let url = root.appendingPathComponent(document.file)
    for (name, appearance) in appearances {
        documents["\(document.id)/\(name)"] = try await builder.build(
            source(document.file), base: url.deletingLastPathComponent(), theme: theme, appearance: appearance,
            targets: everything, to: out.appendingPathComponent("documents/\(document.id)/\(name)"), depth: 3,
            contents: document.contents, titleBlock: true)
    }
    print("document \(document.id)")
}

var wall: [String: BuildReport] = [:]
guard let sample = gallery.documents.first(where: { $0.id == gallery.wall.document }) else {
    throw GalleryError("the wall shows an unknown document")
}
for name in gallery.wall.themes {
    let theme = try SiteTheme(named: name, gallery: gallery)
    for (mode, appearance) in appearances {
        wall["\(theme.slug)/\(mode)"] = try await builder.build(
            source(sample.file), base: root.appendingPathComponent(sample.file).deletingLastPathComponent(),
            theme: theme, appearance: appearance, targets: [.html, .pdf],
            to: out.appendingPathComponent("wall/\(theme.slug)/\(mode)"), depth: 3, titleBlock: true)
    }
    print("theme \(name)")
}

var syntax: [String: BuildReport] = [:]
let plain = try SiteTheme(named: gallery.syntax.theme, gallery: gallery)
for item in list.groups.flatMap(\.items) {
    for (mode, appearance) in appearances {
        syntax["\(item.id)/\(mode)"] = try await builder.build(
            source("\(gallery.syntax.directory)/\(item.id).md"), base: root.appendingPathComponent(gallery.syntax.base),
            theme: plain, appearance: appearance,
            targets: mode == "light" ? [.html, .pdf, .typst, .latex, .text, .trace] : [.html, .pdf],
            to: out.appendingPathComponent("syntax/\(item.id)/\(mode)"), depth: 3, titleBlock: item.titleBlock ?? false)
    }
}
print("syntax \(syntax.count / 2)")

guard let live = gallery.documents.first(where: { $0.id == gallery.session.document }) else {
    throw GalleryError("the session opens an unknown document")
}
try write(try await SessionStory.tell(gallery.session, source: source(live.file), title: live.title), to: "session.json")

// A strict build refuses a formula that cannot be set, and writes nothing.
let broken = "The answer is $\\frac{1}{$.\n"
let refused = out.appendingPathComponent("refused")
var refusal: Refusal?
do {
    _ = try await builder.build(
        SourceText(broken), base: root, theme: plain, appearance: .light, targets: [.html, .pdf], to: refused, depth: 1,
        policy: .strict)
} catch let error as PublicationError {
    let written = (try? FileManager.default.contentsOfDirectory(atPath: refused.path).count) ?? 0
    refusal = Refusal(source: broken, message: error.description, files: written)
}
guard let refusal else { throw GalleryError("the strict build published a broken formula") }

var native: [String] = []
#if os(macOS)
let platform = "macOS"
if !arguments.contains("--no-native") {
    native = try await NativeViews.draw(gallery: gallery, fonts: out.appendingPathComponent("fonts"), root: root, to: out.appendingPathComponent("native"))
}
#else
let platform = "Linux"
#endif

try write(
    Info(
        platform: platform,
        diagrams: !syntax.values.contains { $0.notes.contains { $0.message.contains("iagram") } },
        native: native, documents: documents, wall: wall, syntax: syntax, strict: refusal),
    to: "info.json")
print("wrote \(out.path)")
