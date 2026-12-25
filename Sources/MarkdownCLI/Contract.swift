// SPDX-License-Identifier: Apache-2.0
import MarkdownCommandLine
import MarkdownCompiler

private let semantics = [
    OptionSpecification(
        "--semantics", value: "preset", choices: ["standard", "publication"],
        "What the source means: publication reads YAML front matter as metadata."),
    OptionSpecification("--math-languages", value: "a,b", "Languages of code fences that are formulas."),
    OptionSpecification("--diagram-languages", value: "a,b", "Languages of code fences that are diagrams."),
    OptionSpecification("--front-matter", value: "state", choices: ["on", "off"], "Overrides the preset."),
]
private let messages = OptionSpecification(
    "--diagnostics", value: "format", choices: ["human", "json"],
    "Messages on standard error: text or one JSON object per line. Default: human.")
private let artwork = [
    OptionSpecification("--no-math", "Renders no formulas."),
    OptionSpecification("--no-diagrams", "Renders no diagrams."),
    OptionSpecification("--width", value: "points", "Width for diagrams."),
    OptionSpecification("--max-renders", value: "n", "Renders at most n formulas and diagrams."),
]
private let targets = OptionSpecification(
    "--target", value: "a,b", choices: OutputTarget.allCases.map(\.rawValue), isList: true,
    "What to write. Default: html,text,trace,manifest.")

let contract = CommandLineContract(
    name: "swift-markdown", aliases: ["mdc"], version: markdownEngineVersion,
    summary: "builds documents from Markdown",
    commands: [
        CommandSpecification(
            "build", "Writes a document in one or more formats.", operands: ["file"],
            options: [
                OptionSpecification("--output", aliases: ["-o", "--out"], value: "directory", "Where the files go. Required."),
                targets,
                OptionSpecification("--strict", "Writes nothing unless every formula, diagram and image is exact."),
                OptionSpecification("--force", "Replaces a directory that holds other files."),
                OptionSpecification("--paper", value: "size", choices: ["a4", "letter"], "Paper of DOCX, ODT and LaTeX."),
                OptionSpecification("--title-block", "Writes title, author and date before the text."),
                OptionSpecification("--contents", value: "levels", choices: (1...6).map(String.init), "Writes a table of contents."),
                OptionSpecification("--dark-variants", "Adds dark artwork to HTML and EPUB."),
            ] + artwork + semantics + [messages],
            discussion: """
                The directory appears complete or not at all, and replaces an earlier build. Without
                --strict a missing picture falls back to its source with a warning. - reads the
                document from standard input; images are then looked up in the current directory.
                """),
        CommandSpecification(
            "check", "Builds without writing and reports what a strict build would refuse.", operands: ["file"],
            options: [targets] + artwork + semantics + [messages],
            discussion: "Exit status 1 means that there are problems."),
        CommandSpecification(
            "trace", "Prints how a document is read: blocks, formulas, pictures and positions.", operands: ["file"],
            options: [OptionSpecification("--output", aliases: ["-o"], value: "file", "Writes to a file instead.")] + semantics
                + [messages]),
        CommandSpecification(
            "plan", "Prints what a reader renders for the visible blocks.", operands: ["file"],
            options: [
                OptionSpecification("--visible", value: "first..<end", "Visible blocks. Default: 0..<3."),
                OptionSpecification("--prefetch", value: "n", "Blocks to prepare after them. Default: 2."),
            ] + artwork.filter { $0.name != "--max-renders" } + semantics + [messages]),
        CommandSpecification(
            "stream", "Feeds a document to a session in chunks and measures it.", operands: ["file"],
            options: [
                OptionSpecification("--chunk", value: "bytes", "Bytes per chunk. Default: 8192."),
                OptionSpecification("--updates", value: "policy", choices: ["every", "batched"], "When a chunk gives a preview."),
            ] + semantics + [messages]),
        CommandSpecification(
            "capabilities", "Describes commands, options and exit status.",
            options: [OptionSpecification("--json", "As JSON, which is the only format.")]),
        CommandSpecification(
            "completions", "Prints completions for a shell.", operands: ["shell"], operandChoices: CommandLineContract.shells),
    ])
