// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

/// 0.2.0: identity of what one prepared block renders, independent of the
/// document revision and of the block's position.
///
/// The key is a SHA-256 digest of:
/// - the preparer profile, the parse configuration and the math profile;
/// - the block's kind and its exact UTF-8 source bytes
///   (``PreparedBlock/utf8Range``);
/// - the block's prepared content, including resolved link and image
///   destinations, so a changed reference definition elsewhere changes the
///   key of every block that uses it;
/// - its endnote context: the numbers of the footnote references it
///   contains and, for an endnote definition, its number and how many
///   references point to it (its backlinks).
///
/// Equal keys mean the block prepares to the same content in the same
/// context, so a host-owned stack of block views can keep a block's layout
/// and artwork when another block was edited. Special-content admission
/// and style are presentation inputs; they are keyed separately.
/// Keys are process-independent values, but they are identities, not
/// persistent anchors or edit grants.
public struct BlockContentKey: Hashable, Sendable, CustomStringConvertible {
    let a: UInt64, b: UInt64, c: UInt64, d: UInt64

    init(digest: [UInt8]) {
        precondition(digest.count == 32)
        func word(_ offset: Int) -> UInt64 {
            digest[offset..<offset + 8].reduce(0) { $0 << 8 | UInt64($1) }
        }
        a = word(0); b = word(8); c = word(16); d = word(24)
    }

    /// The digest in lower-case hexadecimal.
    public var description: String {
        [a, b, c, d].map { word in
            let hex = String(word, radix: 16)
            return String(repeating: "0", count: 16 - hex.count) + hex
        }.joined()
    }
}

extension PreparedMarkdownDocument {
    /// 0.2.0: the exact source text of `block`, sliced by its UTF-8 range.
    /// Nil when the block has no range or the range does not lie on
    /// character boundaries of this document's source.
    public func source(of block: PreparedBlock) -> Substring? {
        guard let range = block.utf8Range, range.lowerBound >= 0,
              range.upperBound <= source.utf8.count else { return nil }
        let utf8 = source.utf8
        let lower = utf8.index(utf8.startIndex, offsetBy: range.lowerBound)
        let upper = utf8.index(lower, offsetBy: range.count)
        guard let start = lower.samePosition(in: source),
              let end = upper.samePosition(in: source) else { return nil }
        return source[start..<end]
    }

    /// 0.2.0: the top-level block with `key`, if any (the first one when
    /// identical blocks repeat).
    public func block(withContentKey key: BlockContentKey) -> PreparedBlock? {
        blocks.first { $0.contentKey == key }
    }
}

/// Endnote context the preparer collects before projecting blocks.
struct BlockKeyContext {
    let profile: [UInt8]
    /// Footnote reference literals (resolved numbers) and their counts.
    let referenceCounts: [String: Int]
}

/// Length-delimited, unambiguous encoding of a block's prepared content.
/// Node IDs and backend coordinates are never encoded: they depend on the
/// revision and the block's position.
struct BlockContentEncoder {
    private(set) var encoder = ContentRevisionEncoder()

    init(context: BlockKeyContext, tag: String, bytes: ArraySlice<UInt8>?) {
        encoder.append(bytes: Array("swiftuimd.block/1".utf8))
        encoder.append(bytes: context.profile)
        text(tag)
        if let bytes {
            encoder.append(integer: 1)
            encoder.append(bytes: Array(bytes))
        } else {
            encoder.append(integer: 0)
        }
    }

    mutating func text(_ value: String) { encoder.append(bytes: Array(value.utf8)) }
    mutating func integer(_ value: Int) { encoder.append(integer: UInt64(bitPattern: Int64(value))) }
    mutating func key(_ value: BlockContentKey) {
        for word in [value.a, value.b, value.c, value.d] { encoder.append(integer: word) }
    }

    mutating func formula(_ value: PreparedFormula) {
        text(value.literal)
        text(value.fallback)
        text(String(describing: value.origin))
    }

    mutating func inlines(_ values: [PreparedInline], context: BlockKeyContext) {
        integer(values.count)
        for run in values {
            integer(Int(run.traits.rawValue))
            integer(run.semanticRolePath.count)
            for role in run.semanticRolePath { text(role.rawValue) }
            if let link = run.link {
                integer(1)
                text(link.destination)
                text(link.title)
            } else {
                integer(0)
            }
            switch run.content {
            case .text(let value): text("text"); text(value)
            case .softBreak: text("soft")
            case .hardBreak: text("hard")
            case .code(let value): text("code"); text(value)
            case .mathInline(let value): text("math"); formula(value)
            case .image(let image):
                text("image")
                text(image.destination)
                text(image.title)
                inlines(image.alt, context: context)
            case .opaque(.html(let value)): text("html"); text(value)
            case .opaque(.custom(let enter, let exit, let children)):
                text("custom"); text(enter); text(exit); integer(children ? 1 : 0)
            case .footnoteReference(let literal):
                // The resolved number is the literal; its definition is the
                // literal-th endnote.
                text("note"); text(literal)
            }
        }
    }

    var key: BlockContentKey { BlockContentKey(digest: encoder.digest) }
}
