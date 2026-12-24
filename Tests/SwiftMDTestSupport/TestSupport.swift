// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD

#if canImport(FoundationXML)
import FoundationXML
#endif

/// Small fixtures and readers shared by the writer tests.
public enum TestSupport {
    /// A 64 × 32 PNG.
    public static let png = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAEAAAAAgCAIAAAAt/+nTAAAAQ0lEQVR4nO3PQQ3AIADAQEAIOpGD1IngcVnSU9DOfc/4s6UDXjWgNaA1oDWgNaA1oDWgNaA1oDWgNaA1oDWgNaA1oH1R+gF21ZMy3AAAAABJRU5ErkJggg=="
    )!

    /// A 64 × 32 baseline JPEG.
    public static let jpeg = Data(
        base64Encoded:
            "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAgAEADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwCpRRRVHxAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAf//Z"
    )!

    /// A small SVG with an intrinsic size.
    public static let svg = Data(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"20\"><rect width=\"40\" height=\"20\"/></svg>"
            .utf8)

    /// The stored entries of a ZIP written by ``StoredZIPArchive``, in archive order.
    ///
    /// This reads only the local headers of our own deterministic archives; it is
    /// not a general ZIP reader.
    public static func entries(_ archive: Data) -> [(name: String, data: Data)] {
        let b = [UInt8](archive)
        func u16(_ n: Int) -> Int { Int(b[n]) | Int(b[n + 1]) << 8 }
        func u32(_ n: Int) -> Int { u16(n) | u16(n + 2) << 16 }
        var result: [(String, Data)] = []
        var i = 0
        while i + 30 <= b.count, u32(i) == 0x0403_4b50 {
            let count = u32(i + 18)
            let nameLength = u16(i + 26)
            let start = i + 30 + nameLength + u16(i + 28)
            guard u16(i + 8) == 0, start + count <= b.count else { return [] }
            result.append(
                (String(decoding: b[(i + 30)..<(i + 30 + nameLength)], as: UTF8.self), Data(b[start..<start + count])))
            i = start + count
        }
        return result
    }

    /// The entry with a name, as UTF-8 text.
    public static func text(_ archive: Data, _ name: String) -> String? {
        entries(archive).first { $0.name == name }.map { String(decoding: $0.data, as: UTF8.self) }
    }

    /// Whether some bytes are a well-formed XML document.
    public static func isWellFormedXML(_ data: Data) -> Bool {
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        return parser.parse()
    }

    /// Converts a document with LibreOffice to HTML, which keeps footnotes, or
    /// returns nil when LibreOffice is not installed.
    public static func libreOfficeHTML(_ data: Data, extension fileExtension: String) throws -> String? {
        #if os(macOS) || os(Linux)
        let candidates = ["/usr/bin/soffice", "/Applications/LibreOffice.app/Contents/MacOS/soffice"]
        guard let soffice = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else { return nil }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("document.\(fileExtension)")
        try data.write(to: input)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: soffice)
        process.arguments = [
            "-env:UserInstallation=file://\(directory.path)/profile", "--headless", "--convert-to", "html",
            "--outdir", directory.path, input.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let output = directory.appendingPathComponent("document.html")
        return try String(contentsOf: output, encoding: .utf8)
        #else
        return nil
        #endif
    }

    /// Compiles Typst source with the `typst` command and returns the PDF's
    /// text, or nil when `typst` or `pdftotext` is not installed.
    ///
    /// - Throws: ``ToolFailure`` with Typst's message when compilation fails.
    public static func typstText(_ source: String, files: [(path: String, data: Data)] = []) throws -> String? {
        #if os(macOS) || os(Linux)
        guard let typst = executable("typst"), let pdftotext = executable("pdftotext") else { return nil }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(source.utf8).write(to: directory.appendingPathComponent("main.typ"))
        for file in files {
            let url = directory.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: url)
        }
        let pdf = directory.appendingPathComponent("main.pdf").path
        try run(typst, ["compile", "--root", directory.path, directory.appendingPathComponent("main.typ").path, pdf])
        return try run(pdftotext, ["-layout", pdf, "-"])
        #else
        return nil
        #endif
    }

    /// Checks an EPUB with the W3C `epubcheck` command, or returns false when
    /// it is not installed.
    ///
    /// - Throws: ``ToolFailure`` with the report when the publication has errors or warnings.
    public static func epubCheck(_ data: Data) throws -> Bool {
        #if os(macOS) || os(Linux)
        guard let epubcheck = executable("epubcheck") else { return false }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("book.epub")
        try data.write(to: file)
        let report = try run(epubcheck, [file.path, "--failonwarnings"])
        guard report.contains("No errors or warnings detected") else { throw ToolFailure(description: report) }
        return true
        #else
        return false
        #endif
    }

    /// Compiles a LaTeX document with `pdflatex` and returns the PDF's text, or
    /// nil when `pdflatex` or `pdftotext` is not installed.
    ///
    /// - Throws: ``ToolFailure`` with the log when compilation fails.
    ///
    /// - Parameters:
    ///   - engine: The TeX program to run.
    ///   - packages: Packages the text needs. Without them the answer is `nil`.
    public static func latexText(
        _ source: String, files: [(path: String, data: Data)] = [], engine: String = "pdflatex", packages: [String] = []
    ) throws -> String? {
        #if os(macOS) || os(Linux)
        guard let latex = executable(engine), let pdftotext = executable("pdftotext") else { return nil }
        for package in packages {
            guard let kpsewhich = executable("kpsewhich"), (try? run(kpsewhich, [package + ".sty"])) != nil else { return nil }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(source.utf8).write(to: directory.appendingPathComponent("main.tex"))
        for file in files {
            let url = directory.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: url)
        }
        let arguments = [
            "-interaction=nonstopmode", "-halt-on-error", "-no-shell-escape",
            "-output-directory", directory.path, directory.appendingPathComponent("main.tex").path,
        ]
        // Twice, so references resolve.
        try run(latex, arguments, in: directory)
        try run(latex, arguments, in: directory)
        return try run(pdftotext, ["-layout", directory.appendingPathComponent("main.pdf").path, "-"])
        #else
        return nil
        #endif
    }

    /// A command-line tool that failed, with its error output.
    public struct ToolFailure: Error, CustomStringConvertible {
        public let description: String
    }

    #if os(macOS) || os(Linux)
    private static func executable(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return path.split(separator: ":").map { "\($0)/\(name)" }.first(
            where: FileManager.default.isExecutableFile(atPath:))
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String], in directory: URL? = nil) throws -> String {
        let process = Process()
        if let directory { process.currentDirectoryURL = directory }
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let message = error.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ToolFailure(description: String(decoding: data + message, as: UTF8.self))
        }
        return String(decoding: data, as: UTF8.self)
    }
    #endif
}
