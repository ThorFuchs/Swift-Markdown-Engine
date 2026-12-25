// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics

/// Why nothing was published.
public enum PublicationError: Error, Sendable, CustomStringConvertible {
    /// Strict publication found missing or degraded results.
    case incomplete([EngineDiagnostic])
    /// A path would leave the publication directory.
    case invalidPath(String)
    /// The file system refused the operation.
    case fileSystem(String)
    /// The publishing task was cancelled before the outputs moved into place.
    case cancelled

    public var description: String {
        switch self {
        case .incomplete(let problems):
            "Strict publication refused, \(problems.count) problem(s):\n"
                + problems.map { "  \($0)" }.joined(separator: "\n")
        case .invalidPath(let path): "Invalid output path \(path)."
        case .fileSystem(let detail): "File system error: \(detail)"
        case .cancelled: "Publication cancelled."
        }
    }
}

/// Publishes outputs atomically: everything is written to a sibling staging
/// directory and moved into place in one rename. A strict build with any
/// missing, failed, degraded or ambiguously bound artifact publishes nothing.
public enum Publisher {
    /// Writes the targets of a build into `directory`.
    ///
    /// - Returns: Every diagnostic of the published outputs.
    /// - Throws: ``PublicationError``; then `directory` is unchanged.
    @discardableResult
    public static func publish(_ build: FrozenBuild, targets: [OutputTarget], to directory: URL) throws
        -> [EngineDiagnostic]
    {
        try publish([(build, targets)], to: directory)
    }

    /// Writes the targets of several builds of one source into `directory`
    /// as one publication, for targets that need artwork in different
    /// formats (vector pictures for HTML, raster pictures for DOCX). Builds
    /// made with ``Compiler/build(_:request:counters:)`` from one snapshot
    /// share its single parse.
    ///
    /// - Returns: Every diagnostic of the published outputs.
    /// - Throws: ``PublicationError``; then `directory` is unchanged. Strict
    ///   builds refuse when any of their outputs has an error. A cancelled
    ///   task publishes nothing (``PublicationError/cancelled``), in preview
    ///   too, so no output carries the fallbacks of cancelled renders.
    @discardableResult
    public static func publish(_ parts: [(build: FrozenBuild, targets: [OutputTarget])], to directory: URL) throws
        -> [EngineDiagnostic]
    {
        var files: [OutputFile] = []
        var diagnostics: [EngineDiagnostic] = []
        var seen = Set<EngineDiagnostic>()
        var blocking: [EngineDiagnostic] = []
        for (build, targets) in parts {
            for target in targets {
                if Task.isCancelled { throw PublicationError.cancelled }
                let output: BuildOutput
                do {
                    output = try build.write(target)
                } catch {
                    throw PublicationError.fileSystem("writer \(target.rawValue) failed: \(error)")
                }
                files += output.files
                for diagnostic in output.diagnostics where seen.insert(diagnostic).inserted {
                    diagnostics.append(diagnostic)
                    if build.policy == .strict, diagnostic.severity == .error { blocking.append(diagnostic) }
                }
            }
        }
        if !blocking.isEmpty { throw PublicationError.incomplete(blocking) }
        try commit(files, to: directory)
        return diagnostics
    }

    /// What stands in `directory` and is no output of a build, sorted.
    /// ``publish(_:to:)`` replaces the whole directory, so a host that lets a
    /// person choose it asks first when this is not empty.
    ///
    /// - Throws: The file system's error when `directory` exists and cannot be listed.
    public static func unrelatedEntries(in directory: URL) throws -> [String] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let outputs: Set<String> = [
            "index.html", "document.epub", "main.typ", "theme.typ", "document.docx", "document.txt", "trace.txt",
            "build-manifest.json", "document.pdf", "document.odt", "document.tex", "theme.sty",
        ]
        let manager = FileManager.default
        return try manager.contentsOfDirectory(atPath: directory.path).flatMap { entry -> [String] in
            if outputs.contains(entry) { return [] }
            // The pictures of the Typst and the LaTeX target. A person's own
            // folder can have the same name, so its files decide.
            guard entry == "assets" || entry == "images",
                let files = try? manager.contentsOfDirectory(atPath: directory.appendingPathComponent(entry).path)
            else { return [entry] }
            return files.filter { $0.wholeMatch(of: /image-[0-9]{4,}\.[a-z]+/) == nil }.map { "\(entry)/\($0)" }
        }.sorted()
    }

    /// Writes files to a staging directory and renames it into place. An
    /// existing `directory` is replaced with everything in it.
    public static func commit(_ files: [OutputFile], to directory: URL) throws {
        let manager = FileManager.default
        let parent = directory.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(".\(directory.lastPathComponent).staging-\(UUID().uuidString)")
        do {
            try manager.createDirectory(at: parent, withIntermediateDirectories: true)
            try manager.createDirectory(at: staging, withIntermediateDirectories: false)
            for file in files {
                let components = file.path.split(separator: "/")
                guard !file.path.hasPrefix("/"), !components.contains(".."), !components.isEmpty else {
                    throw PublicationError.invalidPath(file.path)
                }
                let url = staging.appendingPathComponent(file.path)
                try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(file.data).write(to: url)
            }
            // The last point of no return: after this the old outputs move.
            if Task.isCancelled { throw PublicationError.cancelled }
            if manager.fileExists(atPath: directory.path) {
                let retired = parent.appendingPathComponent(
                    ".\(directory.lastPathComponent).retired-\(UUID().uuidString)")
                try manager.moveItem(at: directory, to: retired)
                do {
                    try manager.moveItem(at: staging, to: directory)
                } catch {
                    try? manager.moveItem(at: retired, to: directory)
                    throw error
                }
                try? manager.removeItem(at: retired)
            } else {
                try manager.moveItem(at: staging, to: directory)
            }
        } catch let error as PublicationError {
            try? manager.removeItem(at: staging)
            throw error
        } catch {
            try? manager.removeItem(at: staging)
            throw PublicationError.fileSystem(String(describing: error))
        }
    }
}
