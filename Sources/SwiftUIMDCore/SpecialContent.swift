// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR10.5 R1: where special content may stand in a document.
public struct SpecialContentPlacement: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// Inside text: a typed inline formula.
    public static let inline = Self(rawValue: 1 << 0)
    /// A block of its own: a typed display formula or an admitted fence.
    public static let block = Self(rawValue: 1 << 1)
}

/// NR10.5 R1: an open special-content kind, for example `math.inline`,
/// `math.display` or `diagram.mermaid`. A kind is an identifier with its
/// placement and its admitted UTF-8 byte limit. It grants no rendering
/// capability by itself: content of a kind renders only when an engine for
/// it completes artwork; everything else keeps its readable source.
public struct SpecialContentKind: Sendable, Hashable, CustomStringConvertible {
    /// Largest admitted limit for any kind.
    public static let maximumUTF8Limit = 1_048_576

    /// Lower-case ASCII letters, digits, `.` and `-`; 1 to 64 bytes.
    public let id: String
    public let placement: SpecialContentPlacement
    public let utf8Limit: Int

    public init?(id: String, placement: SpecialContentPlacement, utf8Limit: Int) {
        guard Self.isValidName(id), !placement.isEmpty,
              placement.isSubset(of: [.inline, .block]),
              (1...Self.maximumUTF8Limit).contains(utf8Limit) else { return nil }
        self.id = id
        self.placement = placement
        self.utf8Limit = utf8Limit
    }

    private init(validated id: String, placement: SpecialContentPlacement, utf8Limit: Int) {
        self.id = id
        self.placement = placement
        self.utf8Limit = utf8Limit
    }

    /// A typed inline formula.
    public static let mathInline = Self(validated: "math.inline", placement: .inline, utf8Limit: 16384)
    /// A typed display formula or a `math` fence.
    public static let mathDisplay = Self(validated: "math.display", placement: .block, utf8Limit: 16384)
    /// A `mermaid` fence.
    public static let mermaid = Self(validated: "diagram.mermaid", placement: .block, utf8Limit: 32768)

    public var description: String { id }

    static func isValidName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (97...122).contains(byte) || (48...57).contains(byte) || byte == 46 || byte == 45
        }
    }
}

/// NR10.5 R1: why an admission table was refused when it was built.
public enum SpecialContentAdmissionError: Error, Sendable, Hashable {
    /// Two rules claim the same typed source.
    case duplicateSource(SpecialContentAdmission.Source)
    /// A fence name must be a single exact info word.
    case invalidFence(String)
    /// The kind cannot stand where the source stands.
    case placementMismatch(SpecialContentAdmission.Source, SpecialContentKind)
}

/// NR10.5 R1: the one explicit, immutable map from typed source to special
/// content kind. Admission is decided at preparation and is part of the
/// plan's identity, never in a view body.
///
/// - Typed formulas come from SwiftGFM's typed math nodes; there is no
///   dollar scanning or second grammar here.
/// - A fence is admitted only when its whole trimmed info string equals the
///   rule's name exactly: no aliases, case folding, extra words, language
///   detection or source scanning. Indented code is never admitted.
/// - Content that no rule admits stays ordinary: a fence is a code block,
///   a formula keeps its delimited fallback.
public struct SpecialContentAdmission: Sendable, Hashable {
    public enum Source: Sendable, Hashable {
        case typedInlineFormula
        case typedDisplayFormula
        /// The exact, whole info string of a fenced code block.
        case fence(String)
    }

    private let rules: [Source: SpecialContentKind]

    public init(_ rules: [(Source, SpecialContentKind)]) throws(SpecialContentAdmissionError) {
        var table: [Source: SpecialContentKind] = [:]
        for (source, kind) in rules {
            switch source {
            case .typedInlineFormula:
                guard kind.placement.contains(.inline) else { throw .placementMismatch(source, kind) }
            case .typedDisplayFormula:
                guard kind.placement.contains(.block) else { throw .placementMismatch(source, kind) }
            case .fence(let name):
                guard Self.isValidFence(name) else { throw .invalidFence(name) }
                guard kind.placement.contains(.block) else { throw .placementMismatch(source, kind) }
            }
            guard table.updateValue(kind, forKey: source) == nil else { throw .duplicateSource(source) }
        }
        self.rules = table
    }

    /// Typed inline and display formulas, `math` and `mermaid` fences.
    public static let standard = try! SpecialContentAdmission([
        (.typedInlineFormula, .mathInline),
        (.typedDisplayFormula, .mathDisplay),
        (.fence("math"), .mathDisplay),
        (.fence("mermaid"), .mermaid),
    ])

    /// Nothing is special: every fence stays code, every formula its fallback.
    public static let none = try! SpecialContentAdmission([])

    /// A new table with one more rule; the same refusals as building one.
    public func adding(_ source: Source, _ kind: SpecialContentKind) throws(SpecialContentAdmissionError) -> Self {
        try Self(rules.map { ($0.key, $0.value) } + [(source, kind)])
    }

    public func kind(for source: Source) -> SpecialContentKind? {
        rules[source]
    }

    /// Only actual fenced AST code blocks; the whole trimmed info string.
    public func kind(for code: PreparedCode) -> SpecialContentKind? {
        guard code.fence != nil else { return nil }
        let info = code.info.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidFence(info) else { return nil }
        return rules[.fence(info)]
    }

    /// Every kind this table can admit.
    public var kinds: Set<SpecialContentKind> { Set(rules.values) }

    /// One info word: ASCII letters, digits, `-`, `+`, `#`, `_`, `.`; 1 to 64 bytes.
    static func isValidFence(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) ||
                [45, 43, 35, 95, 46].contains(byte)
        }
    }
}
