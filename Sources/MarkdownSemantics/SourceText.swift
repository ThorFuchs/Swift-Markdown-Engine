// SPDX-License-Identifier: Apache-2.0
import Synchronization

/// The original bytes of a Markdown document and the text the parser reads.
///
/// The parser reads LF-only text without a byte order mark. Every offset the
/// engine reports is mapped back to the original bytes, so a BOM, CRLF or CR
/// line endings, tabs and multi-byte scalars stay recoverable (ADR 0001,
/// invariant 1). The original bytes and their digest are retained unchanged.
public struct SourceText: Sendable, Hashable {
    /// The original bytes exactly as supplied.
    public let bytes: [UInt8]
    /// Lowercase hexadecimal SHA-256 of ``bytes``, computed on first use:
    /// an interactive edit does not need the document digest, a frozen
    /// build and its manifest do.
    public var sha256: String { digest.value(of: bytes) }
    /// Whether the original starts with a UTF-8 byte order mark.
    public let hasByteOrderMark: Bool
    /// The line endings found in the original.
    public let lineEndings: LineEndingStyle
    /// The text handed to the parser: no BOM, every line ending as LF.
    public let parserText: String

    /// Normalized offsets of removed CR bytes (the offset of the LF that
    /// followed them), ascending.
    private let removedCarriageReturns: [Int]
    private let prefixLength: Int
    private let digest = LazyDigest()

    /// Line endings in the original bytes.
    public enum LineEndingStyle: String, Sendable, Hashable {
        /// No line ending at all.
        case none
        /// Only LF.
        case lf
        /// Only CRLF.
        case crlf
        /// Only lone CR.
        case cr
        /// More than one style.
        case mixed
    }

    /// Why bytes cannot be a source.
    public enum Failure: Error, Sendable, Hashable {
        /// The bytes are not valid UTF-8 at this original offset.
        case invalidUTF8(offset: Int)
    }

    /// Creates a source from UTF-8 bytes.
    /// - Throws: ``Failure/invalidUTF8(offset:)`` for ill-formed UTF-8.
    public init<Bytes: Collection>(bytes: Bytes) throws(Failure) where Bytes.Element == UInt8 {
        let original = Array(bytes)
        if let bad = Self.firstInvalidUTF8Offset(original) { throw .invalidUTF8(offset: bad) }
        self.bytes = original
        let bom = original.starts(with: [0xEF, 0xBB, 0xBF])
        hasByteOrderMark = bom
        prefixLength = bom ? 3 : 0

        var normalized: [UInt8] = []
        normalized.reserveCapacity(original.count)
        var removed: [Int] = []
        var sawLF = false, sawCRLF = false, sawCR = false
        var index = prefixLength
        while index < original.count {
            let byte = original[index]
            if byte == 0x0D {
                if index + 1 < original.count, original[index + 1] == 0x0A {
                    removed.append(normalized.count)
                    sawCRLF = true
                } else {
                    normalized.append(0x0A)
                    sawCR = true
                }
            } else {
                if byte == 0x0A, index == prefixLength || original[index - 1] != 0x0D { sawLF = true }
                normalized.append(byte)
            }
            index += 1
        }
        removedCarriageReturns = removed
        parserText = String(decoding: normalized, as: UTF8.self)
        switch (sawLF, sawCRLF, sawCR) {
        case (false, false, false): lineEndings = .none
        case (true, false, false): lineEndings = .lf
        case (false, true, false): lineEndings = .crlf
        case (false, false, true): lineEndings = .cr
        default: lineEndings = .mixed
        }
    }

    // Every other stored value derives from the bytes.
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.bytes == rhs.bytes }
    public func hash(into hasher: inout Hasher) { hasher.combine(bytes) }

    /// Creates a source from a string's UTF-8 bytes.
    public init(_ text: String) {
        // A Swift string is always valid UTF-8.
        try! self.init(bytes: Array(text.utf8))
    }

    /// The original offset of a parser-text offset. Offsets at a line end map
    /// before the original CR, so an end-exclusive range never swallows half
    /// of a CRLF.
    public func originalOffset(ofParserOffset offset: Int) -> Int {
        var low = 0, high = removedCarriageReturns.count
        while low < high {
            let mid = (low + high) / 2
            if removedCarriageReturns[mid] < offset { low = mid + 1 } else { high = mid }
        }
        return offset + prefixLength + low
    }

    /// The original byte range of a parser-text byte range.
    public func originalRange(ofParserRange range: Range<Int>) -> Range<Int> {
        originalOffset(ofParserOffset: range.lowerBound)..<originalOffset(ofParserOffset: range.upperBound)
    }

    /// The original byte range of a line, counted from 1, without its line ending. Nil past the end.
    func originalRange(ofLine line: Int) -> Range<Int>? {
        var start = 0, current = 1
        let text = parserText.utf8
        for (offset, byte) in text.enumerated() where byte == 0x0A {
            if current == line { return originalRange(ofParserRange: start..<offset) }
            start = offset + 1
            current += 1
        }
        return current == line ? originalRange(ofParserRange: start..<text.count) : nil
    }

    /// The original bytes in a range, or nil when out of bounds.
    public func originalBytes(in range: Range<Int>) -> ArraySlice<UInt8>? {
        guard range.lowerBound >= 0, range.upperBound <= bytes.count else { return nil }
        return bytes[range]
    }

    /// Whether an original offset lies on a UTF-8 scalar boundary.
    public func isScalarBoundary(_ offset: Int) -> Bool {
        guard offset >= 0, offset <= bytes.count else { return false }
        guard offset < bytes.count else { return true }
        return bytes[offset] & 0xC0 != 0x80
    }

    /// The offset of the first ill-formed UTF-8 sequence, or nil.
    static func firstInvalidUTF8Offset(_ bytes: [UInt8]) -> Int? {
        var index = 0
        while index < bytes.count {
            let length = UTF8Prefix.sequenceLength(bytes, at: index)
            switch length {
            case .complete(let count): index += count
            case .incomplete, .invalid: return index
            }
        }
        return nil
    }
}

/// UTF-8 sequence classification, shared by sources and streams.
public enum UTF8Prefix {
    /// What starts at an offset.
    public enum Sequence: Sendable, Hashable {
        /// A well-formed scalar of this many bytes.
        case complete(Int)
        /// A valid prefix cut off by the end of the buffer.
        case incomplete
        /// An ill-formed sequence.
        case invalid
    }

    /// Classifies the sequence at `index` following Unicode Table 3-7.
    public static func sequenceLength(_ bytes: [UInt8], at index: Int) -> Sequence {
        let first = bytes[index]
        let count: Int
        var lower: UInt8 = 0x80, upper: UInt8 = 0xBF
        switch first {
        case 0x00...0x7F: return .complete(1)
        case 0xC2...0xDF: count = 2
        case 0xE0: count = 3; lower = 0xA0
        case 0xE1...0xEC, 0xEE...0xEF: count = 3
        case 0xED: count = 3; upper = 0x9F
        case 0xF0: count = 4; lower = 0x90
        case 0xF1...0xF3: count = 4
        case 0xF4: count = 4; upper = 0x8F
        default: return .invalid
        }
        for offset in 1..<count {
            guard index + offset < bytes.count else { return .incomplete }
            let byte = bytes[index + offset]
            let (lo, hi) = offset == 1 ? (lower, upper) : (UInt8(0x80), UInt8(0xBF))
            guard byte >= lo, byte <= hi else { return .invalid }
        }
        return .complete(count)
    }
}

/// The source digest, computed once and shared by copies of a source.
private final class LazyDigest: Sendable {
    private let storage = Mutex<String?>(nil)

    func value(of bytes: [UInt8]) -> String {
        if let known = storage.withLock({ $0 }) { return known }
        let computed = ContentDigest.sha256Hex(bytes)
        storage.withLock { $0 = computed }
        return computed
    }
}
