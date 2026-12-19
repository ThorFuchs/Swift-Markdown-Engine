// SPDX-License-Identifier: Apache-2.0

/// A formula a ``TypstWriter/MathRenderer`` should translate to Typst math.
public struct TypstMathRequest: Sendable, Hashable {
    /// The formula's TeX, without delimiters.
    public let tex: String
    /// Whether the formula is a display formula rather than inline.
    public let display: Bool
    /// The macros defined by earlier formulas of the document, starting with
    /// the macros given to ``TypstWriter/init(math:macros:preamble:)``.
    public let macros: [String: String]

    /// Creates a request.
    public init(tex: String, display: Bool, macros: [String: String] = [:]) {
        self.tex = tex
        self.display = display
        self.macros = macros
    }
}

/// Typst math for one formula, as a ``TypstWriter/MathRenderer`` returns it.
public struct TypstMath: Sendable, Hashable {
    /// The Typst math, without `$` delimiters. Trusted: it is inserted as Typst source.
    public var body: String
    /// The equation number, such as `(3)` for `\tag{3}`. A display formula
    /// shows it at the right margin; an inline formula leaves it out and
    /// reports ``SemanticDiagnostic/Code/mathApproximated``.
    public var tag: String?
    /// Whether the Typst math matches the TeX exactly. When false, the writer
    /// reports ``SemanticDiagnostic/Code/mathApproximated`` with ``notes``.
    public var isExact: Bool
    /// What was approximated, for the diagnostic.
    public var notes: [String]
    /// The macros for the next formula; nil keeps the current ones.
    public var macros: [String: String]?

    /// Creates Typst math for a formula.
    public init(
        body: String, tag: String? = nil, isExact: Bool = true, notes: [String] = [],
        macros: [String: String]? = nil
    ) {
        self.body = body
        self.tag = tag
        self.isExact = isExact
        self.notes = notes
        self.macros = macros
    }
}
