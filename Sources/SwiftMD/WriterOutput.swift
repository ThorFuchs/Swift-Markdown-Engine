// SPDX-License-Identifier: Apache-2.0

/// A writer's result: the output and how content was simplified on the way.
public struct WriterOutput<Value: Sendable>: Sendable {
    /// The written output.
    public let value: Value
    /// Projection diagnostics followed by the writer's own, in document order per source.
    public let diagnostics: [SemanticDiagnostic]

    /// Creates an output.
    public init(value: Value, diagnostics: [SemanticDiagnostic]) {
        self.value = value
        self.diagnostics = diagnostics
    }
}
