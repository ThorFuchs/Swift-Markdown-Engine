// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCommandLine
import MarkdownCompiler
import MarkdownSemantics
import Testing
@testable import swift_markdown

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
        #expect(json["version"] as? String == markdownEngineVersion && json["schema"] as? Int == 1)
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
    }

    /// Every output has a name that ``Publisher/unrelatedEntries(in:)`` knows.
    @Test func everyTargetWritesKnownNames() async throws {
        let build = try await Compiler.build(CompilationRequest(source: SourceText("# T\n\nText.\n")))
        var files: [OutputFile] = []
        for target in OutputTarget.allCases where target != .pdf { files += try build.write(target).files }
        files.append(OutputFile(path: "document.pdf", data: []))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("out-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try Publisher.commit(files, to: directory)
        #expect(try Publisher.unrelatedEntries(in: directory) == [])
    }
}
