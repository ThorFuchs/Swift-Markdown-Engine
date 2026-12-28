// SPDX-License-Identifier: Apache-2.0
import Foundation

/// `reference.json` as written.
struct ReferenceFile: Decodable {
    struct Chapter: Decodable {
        var id: String
        var title: String
        var symbol: String
        var summary: String
        var entries: [Entry]
    }
    struct Entry: Decodable {
        var id: String
        var title: String
        var syntax: String
        var summary: String
        var origin: Origin
        var support: [String: Support]?
        var pitfall: String?
        var keywords: [String]
        var related: [String]?
        var examples: [Example]
    }
    struct Example: Decodable {
        var title: String
        var file: String
        var note: String?
    }
    var chapters: [Chapter]
}

public enum ReferenceError: Error, Sendable, Hashable, CustomStringConvertible {
    case missingResources
    case unknownProgram(String, entry: String)
    case unreadable(String)

    public var description: String {
        switch self {
        case .missingResources: "The app lacks its reference files."
        case .unknownProgram(let name, let entry): "The entry \(entry) names an unknown program: \(name)."
        case .unreadable(let file): "The file \(file) could not be read."
        }
    }
}

extension Reference {
    /// Reads the reference that comes with the module.
    public static func bundled() throws -> Reference {
        guard let folder = Bundle.module.resourceURL?.appendingPathComponent("Reference") else {
            throw ReferenceError.missingResources
        }
        return try Reference(folder: folder)
    }

    init(folder: URL) throws {
        let data = try Self.read("reference.json", in: folder)
        let file = try JSONDecoder().decode(ReferenceFile.self, from: data)
        chapters = try file.chapters.map { chapter in
            Chapter(
                id: chapter.id, title: chapter.title, symbol: chapter.symbol, summary: chapter.summary,
                entries: try chapter.entries.map { try Self.entry($0, in: folder) })
        }
    }

    private static func entry(_ entry: ReferenceFile.Entry, in folder: URL) throws -> Entry {
        var exceptions: [Program: Support] = [:]
        for (name, support) in entry.support ?? [:] {
            guard let program = Program(rawValue: name) else {
                throw ReferenceError.unknownProgram(name, entry: entry.id)
            }
            exceptions[program] = support
        }
        let examples = try entry.examples.map { example in
            let data = try read("examples/\(example.file)", in: folder)
            return Example(
                id: String(example.file.prefix { $0 != "." }), title: example.title, note: example.note,
                source: String(decoding: data, as: UTF8.self))
        }
        return Entry(entry, exceptions: exceptions, examples: examples)
    }

    private static func read(_ name: String, in folder: URL) throws -> Data {
        do {
            return try Data(contentsOf: folder.appendingPathComponent(name))
        } catch {
            throw ReferenceError.unreadable(name)
        }
    }

    /// The bytes of a picture that the examples name, such as `images/loaves.png`. Any other address, also one
    /// that a person types, has none.
    public static func image(at destination: String) -> Data? {
        guard images.contains(destination), let folder = Bundle.module.resourceURL else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent("Reference/\(destination)"))
    }

    /// The pictures that come with the reference.
    public static let images: Set<String> = ["images/loaves.png"]
}
