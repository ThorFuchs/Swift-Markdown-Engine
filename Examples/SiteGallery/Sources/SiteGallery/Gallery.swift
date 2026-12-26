// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import FontPackMath
import FontPackMono
import FontPackSans
import FontPackSerif
import Foundation

/// `Docs/Site/gallery.json`: the documents, the themes and the fonts of the site.
struct Gallery: Decodable {
    struct Font: Decodable {
        var family: String
        var pack: String
        var folder: String
        var files: [String]?
    }
    struct Document: Decodable {
        var id: String
        var file: String
        var theme: String
        var title: String
        var contents: Int?
        var native: Bool?
    }
    struct Wall: Decodable {
        var document: String
        var themes: [String]
    }
    struct Syntax: Decodable {
        var theme: String
        var directory: String
        var base: String
    }
    struct Session: Decodable {
        struct Edit: Decodable {
            var find: String
            var replace: String
        }
        var document: String
        var chunk: Int
        var edit: Edit
    }
    /// Fonts a theme names, and the free font that stands in for each.
    var themeFonts: [String: Font]
    /// For browsers on machines without a math font.
    var mathFont: Font
    /// Light and dark color for each word role of code. The built-in themes leave these roles open.
    var codeColors: [String: [String]]
    var documents: [Document]
    var wall: Wall
    var syntax: Syntax
    var session: Session
}

/// `Docs/Site/syntax.json`: only what the outputs depend on.
struct SyntaxList: Decodable {
    struct Group: Decodable {
        var items: [Item]
    }
    struct Item: Decodable {
        var id: String
        var titleBlock: Bool?
    }
    var groups: [Group]
}

struct GalleryError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

/// The font files for the PDFs and for the pages that show the HTML output.
struct Fonts {
    struct File {
        var family: String
        var name: String
        var italic: Bool
        /// A single weight, or the range of a variable font.
        var weight: String
        var data: Data
    }
    var files: [File] = []
    var licences: [(name: String, data: Data)] = []

    private var mathFamily: String

    init(_ gallery: Gallery) throws {
        mathFamily = gallery.mathFont.family
        let fonts = gallery.themeFonts.values + [gallery.mathFont]
        for font in fonts.sorted(by: { $0.family < $1.family }) {
            let bundle: Bundle
            switch font.pack {
            case "Sans": bundle = FontPackSans.bundle
            case "Serif": bundle = FontPackSerif.bundle
            case "Math": bundle = FontPackMath.bundle
            case "Mono": bundle = FontPackMono.bundle
            default: throw GalleryError("unknown font pack \(font.pack)")
            }
            guard let folder = bundle.resourceURL?.appendingPathComponent("Fonts/\(font.folder)") else {
                throw GalleryError("no resources in font pack \(font.pack)")
            }
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { ($0.hasSuffix(".ttf") || $0.hasSuffix(".otf")) && (font.files?.contains($0) ?? true) }.sorted()
            guard !names.isEmpty else { throw GalleryError("no font files for \(font.family)") }
            for name in names {
                let weight =
                    name.contains("wght") ? "100 900"
                    : name.contains("SemiBold") ? "600" : name.contains("Bold") ? "700" : "400"
                // Brackets of variable fonts are awkward in a URL.
                let plain = name.replacingOccurrences(of: #"\[.*\]"#, with: "", options: .regularExpression)
                files.append(
                    File(
                        family: font.family, name: plain, italic: name.contains("Italic"), weight: weight,
                        data: try Data(contentsOf: folder.appendingPathComponent(name))))
            }
            licences.append(("\(font.folder)-OFL.txt", try Data(contentsOf: folder.appendingPathComponent("OFL.txt"))))
        }
    }

    /// Font rules for a page that lies `depth` folders below the fonts' parent.
    func stylesheet(depth: Int) -> String {
        let root = String(repeating: "../", count: depth)
        return files.map { file in
            """
            @font-face { font-family: "\(file.family)"; font-style: \(file.italic ? "italic" : "normal"); \
            font-weight: \(file.weight); font-display: swap; src: url("\(root)fonts/\(file.name)"); }
            """
        }.joined(separator: "\n") + "\nmath { font-family: \"\(mathFamily)\", math; }"
    }

    func write(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in files { try file.data.write(to: directory.appendingPathComponent(file.name)) }
        for licence in licences { try licence.data.write(to: directory.appendingPathComponent(licence.name)) }
    }
}

/// A built-in theme with free fonts and with colors for code.
struct SiteTheme {
    var theme: StyleTheme
    var resolved: ResolvedTheme
    var slug: String

    init(named name: String, gallery: Gallery) throws {
        guard var theme = (BuiltinThemes.all + BuiltinThemes.readerPresets).first(where: { $0.name == name }) else {
            throw GalleryError("no built-in theme is called \(name)")
        }
        for index in theme.fonts.indices {
            guard let font = gallery.themeFonts[theme.fonts[index].family] else {
                throw GalleryError("\(name) names \(theme.fonts[index].family), and gallery.json has no font for it")
            }
            theme.fonts[index].family = font.family
        }
        for (role, colors) in gallery.codeColors.sorted(by: { $0.key < $1.key }) {
            guard let style = DocumentStyleRole(rawValue: role), colors.count == 2 else {
                throw GalleryError("codeColors: \(role)")
            }
            theme.colors.append(ThemeColor(id: "color/\(role)", label: role, light: colors[0], dark: colors[1]))
            theme.styles.append(ThemeRoleStyle(role: style, foregroundRef: "color/\(role)"))
        }
        theme.formatVersion = StyleTheme.currentFormatVersion
        self.theme = theme
        resolved = try ResolvedTheme(theme)
        slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
    }
}
