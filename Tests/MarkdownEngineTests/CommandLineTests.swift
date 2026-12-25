// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCommandLine
import MarkdownCompiler
import MarkdownSemantics
import Testing
@testable import MarkdownCLI

/// The command line as a contract: what scripts may rely on from 1.0 on.
@Suite struct CommandLineTests {
    static let tool = CommandLineContract(
        name: "tool", aliases: ["tl"], version: "1.2.3", summary: "does things",
        commands: [
            CommandSpecification(
                "build", "Builds.", operands: ["file"],
                options: [
                    OptionSpecification("--output", aliases: ["-o"], value: "directory", "Where."),
                    OptionSpecification("--target", value: "a,b", choices: ["html", "pdf"], isList: true, "What."),
                    OptionSpecification("--strict", "It's strict: [all] or nothing."),
                ]),
            CommandSpecification("completions", "Completes.", operands: ["shell"], operandChoices: ["bash"]),
        ])

    @Test func readsOptionsOperandsAndTheEndOfOptions() throws {
        let call = try Self.tool.parse(["build", "-o", "out", "--target=html,pdf", "a.md", "--strict"])
        #expect(call.operands == ["a.md"])
        #expect(call.value("--output") == "out" && call.list("--target") == ["html", "pdf"] && call.has("--strict"))
        #expect(try Self.tool.parse(["build", "-"]).operands == ["-"])
        #expect(try Self.tool.parse(["build", "--", "--strict"]).operands == ["--strict"])
    }

    @Test(arguments: [
        [], ["bild"], ["build"], ["build", "a", "b"], ["build", "a", "--strikt"], ["build", "a", "-o"],
        ["build", "a", "--target", "html,doc"], ["build", "a", "--target", ""], ["build", "a", "--strict=yes"],
        ["build", "a", "--strict", "--strict"], ["completions", "tcsh"],
    ])
    func refusesEveryWrongCall(arguments: [String]) {
        #expect(throws: UsageError.self) { try Self.tool.parse(arguments) }
    }

    @Test func statusCodesAreFixed() {
        #expect(ExitStatus.allCases.map(\.rawValue) == [0, 1, 2, 3, 4, 5, 6, 7, 70, 130])
    }

    @Test func helpCapabilitiesAndCompletionsNameEveryOption() throws {
        let json = try #require(
            JSONSerialization.jsonObject(with: Data(contract.capabilities().utf8)) as? [String: Any])
        // The names that `jnc` of Swift-JSON 2.1 uses.
        #expect(json["version"] as? Int == 1)
        #expect((json["executable"] as? [String: Any])?["version"] as? String == markdownEngineVersion)
        let statuses = try #require(json["exitStatuses"] as? [[String: Any]])
        #expect(statuses.compactMap { $0["status"] as? Int } == ExitStatus.allCases.map { Int($0.rawValue) })
        #expect(statuses.allSatisfy { $0["meaning"] is String })
        #expect(Set(ExitStatus.allCases.map(\.code)).count == ExitStatus.allCases.count)
        #expect((json["commands"] as? [Any])?.count == contract.commands.count)
        for command in contract.commands {
            #expect(contract.help.contains("  \(command.name) "))
            for option in command.options {
                #expect(contract.help(for: command).contains(option.name))
                #expect(contract.completions(for: "bash")?.contains(option.name) == true)
                #expect(contract.completions(for: "zsh")?.contains(option.name) == true)
                #expect(contract.completions(for: "fish")?.contains("-l " + option.name.dropFirst(2)) == true)
            }
        }
    }

    @Test func theVersionIsTheOneOfTheRelease() throws {
        let file = try String(contentsOf: Pilot.root.appendingPathComponent("VERSION"), encoding: .utf8)
        #expect(file.trimmingCharacters(in: .whitespacesAndNewlines) == markdownEngineVersion)
    }

    @Test func aDirectoryWithOtherFilesIsRecognized() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("out-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(try Publisher.unrelatedEntries(in: directory) == [])
        try Publisher.commit(
            [OutputFile(path: "index.html", data: [0x41]), OutputFile(path: "assets/image-0001.png", data: [0x42])],
            to: directory)
        #expect(try Publisher.unrelatedEntries(in: directory) == [])
        try Data([0x43]).write(to: directory.appendingPathComponent("notes.md"))
        #expect(try Publisher.unrelatedEntries(in: directory) == ["notes.md"])
        // A folder of the same name can hold a person's own pictures.
        let images = directory.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
        try Data([0x44]).write(to: images.appendingPathComponent("image-0001.png"))
        try Data([0x44]).write(to: images.appendingPathComponent("holiday.png"))
        #expect(try Publisher.unrelatedEntries(in: directory) == ["images/holiday.png", "notes.md"])
    }

    /// Every output has a name that ``Publisher/unrelatedEntries(in:)`` knows.
    @Test func everyTargetWritesKnownNames() async throws {
        let source = DocumentCompilerTests.qualification
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let media = LocalMedia.catalog(for: snapshot, in: DocumentCompilerTests.qualificationURL.deletingLastPathComponent())
        let build = try await Compiler.build(CompilationRequest(source: source, options: .publication, providers: [media]))
        var files: [OutputFile] = []
        for target in OutputTarget.allCases where target != .pdf { files += try build.write(target).files }
        files.append(OutputFile(path: "document.pdf", data: []))
        #expect(files.contains { $0.path.hasPrefix("assets/") } && files.contains { $0.path.hasPrefix("images/") })
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("out-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try Publisher.commit(files, to: directory)
        #expect(try Publisher.unrelatedEntries(in: directory) == [])
    }
}
