// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What a run of the command line ended with. From 1.0 on a status changes
/// its meaning only with a new major version.
package enum ExitStatus: Int32, CaseIterable, Sendable {
    /// Done.
    case success = 0
    /// `check` found a problem.
    case negative = 1
    /// The call itself is wrong; nothing was read or written.
    case usage = 2
    /// `build --strict` found a problem and wrote nothing.
    case refused = 3
    /// The PDF could not be typeset; nothing was written.
    case typesetting = 4
    /// The source is not a document this tool can read, for example not UTF-8.
    case source = 5
    /// A limit such as `--max-renders` stopped a strict build or a check.
    case limit = 6
    /// A file could not be read or written.
    case inputOutput = 7
    /// A fault of the tool.
    case internalError = 70
    /// Interrupted.
    case cancelled = 130

    /// The `code` of the last line that `--diagnostics json` writes.
    package var code: String {
        switch self {
        case .success: "success"
        case .negative: "problems"
        case .usage: "usage"
        case .refused: "refused"
        case .typesetting: "typesetting"
        case .source: "source"
        case .limit: "limit"
        case .inputOutput: "inputOutput"
        case .internalError: "internal"
        case .cancelled: "cancelled"
        }
    }

    package var meaning: String {
        switch self {
        case .success: "success"
        case .negative: "checked, with problems"
        case .usage: "wrong call"
        case .refused: "strict build refused, nothing written"
        case .typesetting: "PDF not typeset, nothing written"
        case .source: "source is not a readable document"
        case .limit: "limit reached, nothing written"
        case .inputOutput: "a file could not be read or written"
        case .internalError: "internal error"
        case .cancelled: "cancelled"
        }
    }
}

/// One option of a command.
package struct OptionSpecification: Sendable {
    package let name: String
    /// Another spelling, such as `-o`.
    package let aliases: [String]
    /// Name of the value in the help, nil for a flag.
    package let value: String?
    /// The accepted values, empty when any is.
    package let choices: [String]
    /// Whether the value is a comma-separated list of ``choices``.
    package let isList: Bool
    package let summary: String

    package init(
        _ name: String, aliases: [String] = [], value: String? = nil, choices: [String] = [], isList: Bool = false,
        _ summary: String
    ) {
        self.name = name
        self.aliases = aliases
        self.value = value
        self.choices = choices
        self.isList = isList
        self.summary = summary
    }
}

/// One command.
package struct CommandSpecification: Sendable {
    package let name: String
    package let summary: String
    /// Names of the operands, such as `file`.
    package let operands: [String]
    /// The accepted operands, empty when any is.
    package let operandChoices: [String]
    package let options: [OptionSpecification]
    package let discussion: String

    package init(
        _ name: String, _ summary: String, operands: [String] = [], operandChoices: [String] = [],
        options: [OptionSpecification] = [], discussion: String = ""
    ) {
        self.name = name
        self.summary = summary
        self.operands = operands
        self.operandChoices = operandChoices
        self.options = options
        self.discussion = discussion
    }
}

/// A call that does not match the specification.
package struct UsageError: Error, Sendable, Equatable, CustomStringConvertible {
    package let description: String
    package init(_ description: String) { self.description = description }
}

/// A call that does.
package struct Invocation: Sendable, Equatable {
    package let command: String
    package let operands: [String]
    /// Values by option name; a flag has an empty value.
    package let options: [String: String]

    package func value(_ option: String) -> String? { options[option] }
    package func has(_ option: String) -> Bool { options[option] != nil }
    package func list(_ option: String) -> [String]? { options[option]?.split(separator: ",").map(String.init) }
}

/// The whole command line as data: parsing, help, `capabilities` and shell
/// completions all read it, so they cannot disagree.
package struct CommandLineContract: Sendable {
    package let name: String
    package let aliases: [String]
    package let version: String
    package let summary: String
    package let commands: [CommandSpecification]

    package init(name: String, aliases: [String], version: String, summary: String, commands: [CommandSpecification]) {
        self.name = name
        self.aliases = aliases
        self.version = version
        self.summary = summary
        self.commands = commands
    }

    package func command(_ name: String) -> CommandSpecification? { commands.first { $0.name == name } }

    /// Reads a call. `--` ends the options; a lone `-` is an operand.
    package func parse(_ arguments: [String]) throws(UsageError) -> Invocation {
        guard let first = arguments.first else { throw UsageError("no command") }
        guard let command = command(first) else { throw UsageError("unknown command \(first)") }
        var operands: [String] = []
        var options: [String: String] = [:]
        var rest = arguments.dropFirst()
        var optionsEnded = false
        while let argument = rest.popFirst() {
            if optionsEnded || argument == "-" || !argument.hasPrefix("-") {
                operands.append(argument)
                continue
            }
            if argument == "--" {
                optionsEnded = true
                continue
            }
            var name = argument
            var attached: String?
            if argument.hasPrefix("--"), let equals = argument.firstIndex(of: "=") {
                name = String(argument[..<equals])
                attached = String(argument[argument.index(after: equals)...])
            }
            guard let option = command.options.first(where: { $0.name == name || $0.aliases.contains(name) }) else {
                throw UsageError("\(command.name) has no option \(name)")
            }
            guard options[option.name] == nil else { throw UsageError("\(option.name) is given twice") }
            guard let valueName = option.value else {
                guard attached == nil else { throw UsageError("\(option.name) takes no value") }
                options[option.name] = ""
                continue
            }
            guard let value = attached ?? rest.popFirst() else { throw UsageError("\(option.name) needs <\(valueName)>") }
            if !option.choices.isEmpty {
                let given = option.isList ? value.split(separator: ",", omittingEmptySubsequences: false).map(String.init) : [value]
                for item in given where !option.choices.contains(item) {
                    throw UsageError("\(option.name) takes \(option.choices.joined(separator: ", ")), not \(item)")
                }
            }
            options[option.name] = value
        }
        guard operands.count == command.operands.count else {
            throw UsageError(
                operands.count < command.operands.count
                    ? "\(command.name) needs <\(command.operands[operands.count])>"
                    : "\(command.name) does not take \(operands[command.operands.count])")
        }
        if !command.operandChoices.isEmpty {
            for operand in operands where !command.operandChoices.contains(operand) {
                throw UsageError("\(command.name) takes \(command.operandChoices.joined(separator: ", ")), not \(operand)")
            }
        }
        return Invocation(command: command.name, operands: operands, options: options)
    }

    // MARK: Help

    package var help: String {
        let width = commands.map(\.name.count).max() ?? 0
        return """
            \(name) \(version): \(summary)

            usage: \(name) <command> [options]

            \(commands.map { "  \(padded($0.name, width))  \($0.summary)" }.joined(separator: "\n"))

            \(name) help <command> shows the options of a command, \(name) --version the version.

            """
    }

    package func help(for command: CommandSpecification) -> String {
        var usage = "usage: \(name) \(command.name)"
        for operand in command.operands { usage += " <\(operand)>" }
        if !command.options.isEmpty { usage += " [options]" }
        var text = "\(command.summary)\n\n\(usage)\n"
        if !command.options.isEmpty {
            let spellings = command.options.map { option in
                ([option.name] + option.aliases).joined(separator: ", ") + (option.value.map { " <\($0)>" } ?? "")
            }
            let width = spellings.map(\.count).max() ?? 0
            text += "\n"
            for (spelling, option) in zip(spellings, command.options) {
                text += "  \(padded(spelling, width))  \(option.summary)\n"
                if !option.choices.isEmpty {
                    text += "  \(padded("", width))  \(option.choices.joined(separator: ", "))\n"
                }
            }
        }
        if !command.discussion.isEmpty { text += "\n\(command.discussion)\n" }
        return text
    }

    private func padded(_ text: String, _ width: Int) -> String {
        text + String(repeating: " ", count: max(0, width - text.count))
    }

    // MARK: Machine-readable description

    /// Has the shape of `jnc capabilities --json`. Version 1 only gains
    /// members; renaming or removing one needs a new version.
    private struct Capabilities: Encodable {
        struct Executable: Encodable {
            let name: String
            let aliases: [String]
            let version: String
        }
        struct Option: Encodable {
            let name: String
            let aliases: [String]
            let value: String?
            let choices: [String]
            let isList: Bool
            let summary: String
        }
        struct Command: Encodable {
            let name: String
            let summary: String
            let operands: [String]
            let operandChoices: [String]
            let options: [Option]
        }
        struct Status: Encodable {
            let status: Int32
            let meaning: String
        }
        let version = 1
        let executable: Executable
        let commands: [Command]
        let exitStatuses: [Status]
    }

    package func capabilities() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let value = Capabilities(
            executable: .init(name: name, aliases: aliases, version: version),
            commands: commands.map { command in
                .init(
                    name: command.name, summary: command.summary, operands: command.operands,
                    operandChoices: command.operandChoices,
                    options: command.options.map {
                        .init(
                            name: $0.name, aliases: $0.aliases, value: $0.value, choices: $0.choices, isList: $0.isList,
                            summary: $0.summary)
                    })
            },
            exitStatuses: ExitStatus.allCases.map { .init(status: $0.rawValue, meaning: $0.meaning) })
        return String(decoding: try encoder.encode(value), as: UTF8.self) + "\n"
    }

    // MARK: Completions

    package static let shells = ["bash", "zsh", "fish"]

    package func completions(for shell: String) -> String? {
        switch shell {
        case "bash": bashCompletions
        case "zsh": zshCompletions
        case "fish": fishCompletions
        default: nil
        }
    }

    private var programs: [String] { [name] + aliases }

    private var bashCompletions: String {
        let function = "_" + name.replacingOccurrences(of: "-", with: "_")
        var cases = ""
        for command in commands {
            let words = (command.options.flatMap { [$0.name] + $0.aliases } + command.operandChoices).joined(separator: " ")
            cases += "    \(command.name)) words=\"\(words)\" ;;\n"
        }
        var values = ""
        for option in uniqueOptions where !option.choices.isEmpty {
            let spellings = ([option.name] + option.aliases).joined(separator: "|")
            values += "    \(spellings)) COMPREPLY=($(compgen -W \"\(option.choices.joined(separator: " "))\" -- \"$current\")); return ;;\n"
        }
        return """
            \(function)() {
              local current="${COMP_WORDS[COMP_CWORD]}" previous="${COMP_WORDS[COMP_CWORD-1]}" words=""
              if [ "$COMP_CWORD" -eq 1 ]; then
                COMPREPLY=($(compgen -W "\(commands.map(\.name).joined(separator: " ")) --help --version" -- "$current"))
                return
              fi
              case "$previous" in
            \(values)  esac
              case "${COMP_WORDS[1]}" in
            \(cases)  esac
              COMPREPLY=($(compgen -W "$words" -- "$current") $(compgen -f -- "$current"))
            }
            complete -o filenames -F \(function) \(programs.joined(separator: " "))

            """
    }

    /// Every option once, by name; the same name means the same everywhere.
    private var uniqueOptions: [OptionSpecification] {
        var seen = Set<String>()
        return commands.flatMap(\.options).filter { seen.insert($0.name).inserted }
    }

    private var zshCompletions: String {
        func quoted(_ text: String) -> String {
            text.replacingOccurrences(of: "'", with: "'\\''").replacingOccurrences(of: ":", with: "\\:")
                .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
        }
        let function = "_" + name
        var cases = ""
        for command in commands {
            var lines: [String] = []
            for option in command.options {
                let value = option.value.map { value in
                    ":\(value):" + (option.choices.isEmpty ? "_files" : "(\(option.choices.joined(separator: " ")))")
                } ?? ""
                for spelling in [option.name] + option.aliases {
                    lines.append("'\(spelling)[\(quoted(option.summary))]\(value)'")
                }
            }
            for operand in command.operands {
                let source = command.operandChoices.isEmpty ? "_files" : "(\(command.operandChoices.joined(separator: " ")))"
                lines.append("':\(operand):\(source)'")
            }
            cases += "    \(command.name)) _arguments \(lines.joined(separator: " ")) ;;\n"
        }
        return """
            #compdef \(programs.joined(separator: " "))
            \(function)() {
              if (( CURRENT == 2 )); then
                local -a commands
                commands=(\(commands.map { "'\($0.name):\(quoted($0.summary))'" }.joined(separator: " ")))
                _describe command commands
                return
              fi
              local command="$words[2]"
              shift words
              (( CURRENT-- ))
              case "$command" in
            \(cases)  esac
            }
            compdef \(function) \(programs.joined(separator: " "))

            """
    }

    private var fishCompletions: String {
        func quoted(_ text: String) -> String {
            "'" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
        }
        var lines: [String] = []
        for program in programs {
            for command in commands {
                lines.append("complete -c \(program) -n __fish_use_subcommand -a \(command.name) -d \(quoted(command.summary))")
                let condition = "-n '__fish_seen_subcommand_from \(command.name)'"
                for option in command.options {
                    var line = "complete -c \(program) \(condition) -l \(option.name.dropFirst(2))"
                    for alias in option.aliases {
                        line += alias.hasPrefix("--") ? " -l \(alias.dropFirst(2))" : " -s \(alias.dropFirst())"
                    }
                    if option.value != nil { line += " -r" }
                    if !option.choices.isEmpty { line += " -f -a \(quoted(option.choices.joined(separator: " ")))" }
                    lines.append(line + " -d \(quoted(option.summary))")
                }
                if !command.operandChoices.isEmpty {
                    lines.append("complete -c \(program) \(condition) -f -a \(quoted(command.operandChoices.joined(separator: " ")))")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
