// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Shared admission rule for an explicit, single-language fenced code block.
/// No language auto-detection or interpretation of arbitrary fence metadata.
/// NR10.5 R1: fences of the standard special-content table are never
/// highlighted, whatever a host admits; annotation engines revisit this.
public enum CodeHighlightLanguage {
    public static func explicit(for code: PreparedCode) -> String? {
        guard code.fence != nil, SpecialContentAdmission.standard.kind(for: code) == nil else { return nil }
        let info = code.info.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !info.isEmpty, info.utf8.count <= 64,
              info.utf8.allSatisfy({ byte in
                  (65...90).contains(byte) || (97...122).contains(byte) ||
                  (48...57).contains(byte) || [45, 43, 35, 95, 46].contains(byte)
              }) else { return nil }
        let language = info.lowercased()
        guard language != "math", language != "mermaid" else { return nil }
        return language
    }
}

/// A contiguous text segment with the producer's outer-to-inner scope stack.
/// Empty scopes preserve the ordinary, unhighlighted gaps.
public struct PreparedCodeRun: Sendable {
    public let text: String
    public let scopes: [String]

    public init(text: String, scopes: [String]) {
        self.text = text
        self.scopes = scopes
    }
}

public struct PreparedCodeHighlight: Sendable {
    public let id: PreparedNodeID
    public let source: String
    public let language: String
    public let runs: [PreparedCodeRun]

    public init(id: PreparedNodeID, source: String, language: String, runs: [PreparedCodeRun]) {
        self.id = id
        self.source = source
        self.language = language
        self.runs = runs
    }

    /// Check the carrier against the actual typed code occurrence before
    /// applying any style. Admission is independent of provider correctness.
    public func matches(_ code: PreparedCode) -> Bool {
        guard source.utf8.count <= 16 * 1024,
              source.utf8.elementsEqual(code.literal.utf8),
              CodeHighlightLanguage.explicit(for: code) == language,
              runs.count <= 8193 else { return false }
        var remaining = source.utf8.count
        for run in runs {
            let length = run.text.utf8.count
            guard length > 0, length <= remaining, run.scopes.count <= 32,
                  run.scopes.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 128 }) else { return false }
            remaining -= length
        }
        return remaining == 0 && runs.map(\.text).joined().utf8.elementsEqual(source.utf8)
    }
}

public enum CodeHighlightDisposition: Sendable {
    case ready(PreparedCodeHighlight)
    case unsupportedLanguage(String)
    case inputBudgetExceeded
    case outputBudgetExceeded
    case rejected
}

/// Revision-scoped analysis carrier, not a style or resource grant.
public struct PreparedCodeHighlights: Sendable {
    public let revision: UUID
    public let results: [PreparedNodeID: CodeHighlightDisposition]
    public let attempts: Int
    public let analyzedBytes: Int

    public init(revision: UUID, results: [PreparedNodeID: CodeHighlightDisposition],
                attempts: Int, analyzedBytes: Int) {
        self.revision = revision
        self.results = results
        self.attempts = attempts
        self.analyzedBytes = analyzedBytes
    }

    public func highlight(for id: PreparedNodeID, code: PreparedCode) -> PreparedCodeHighlight? {
        guard id.revision == revision, case .ready(let result)? = results[id],
              result.id == id, result.matches(code) else { return nil }
        return result
    }
}

/// Optional host-owned producer. The root has no Swift-Highlight dependency.
/// Implementations must maintain immutable producer semantics for their
/// instance lifetime. Replace the instance to change analysis configuration.
public protocol CodeHighlightProvider: AnyObject, Sendable {
    func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights
}
