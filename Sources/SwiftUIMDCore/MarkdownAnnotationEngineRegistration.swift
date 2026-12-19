// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR10.5 R4: one annotation engine's registration. The engine analyses a
/// prepared document's typed code blocks into scoped runs (highlighting).
/// The registration holds a factory, never an instance: the engine is
/// created only when a document first contains code to analyse. Portable,
/// so a portable adapter can provide its registration.
public struct MarkdownAnnotationEngineRegistration: Sendable {
    /// Stable engine identity; part of every shared analysis's key. Change
    /// it whenever the engine's output for the same document can change.
    public let identity: String
    package let make: @Sendable () throws -> any CodeHighlightProvider

    /// Returns nil for an empty or over-long identity (1 to 256 UTF-8 bytes).
    public init?(identity: String, make: @escaping @Sendable () throws -> any CodeHighlightProvider) {
        guard (1...256).contains(identity.utf8.count) else { return nil }
        self.identity = identity
        self.make = make
    }
}
