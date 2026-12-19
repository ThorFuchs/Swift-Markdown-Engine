// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Pixel dimensions read from a PNG or JPEG header, without decoding the image.
package struct RasterDimensions: Sendable, Hashable {
    package let width: Int
    package let height: Int

    /// Reads the dimensions, or returns nil if the bytes are not a well-formed
    /// PNG or baseline, extended or progressive JPEG header.
    package init?(_ data: Data, format: Artifact.Format) {
        let bytes = [UInt8](data)
        let size: (Int, Int)?
        switch format {
        case .png: size = Self.png(bytes)
        case .jpeg: size = Self.jpeg(bytes)
        default: size = nil
        }
        guard let size, size.0 > 0, size.1 > 0 else { return nil }
        width = size.0
        height = size.1
    }

    private static func png(_ b: [UInt8]) -> (Int, Int)? {
        guard b.count >= 24, b.prefix(8).elementsEqual([137, 80, 78, 71, 13, 10, 26, 10]),
            b[8..<16].elementsEqual([0, 0, 0, 13, 73, 72, 68, 82])
        else { return nil }
        func uint32(_ start: Int) -> Int { b[start..<start + 4].reduce(0) { ($0 << 8) | Int($1) } }
        return (uint32(16), uint32(20))
    }

    private static func jpeg(_ b: [UInt8]) -> (Int, Int)? {
        guard b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 1 < b.count {
            guard b[i] == 0xFF else { return nil }
            while i < b.count, b[i] == 0xFF { i += 1 }
            guard i + 2 < b.count else { return nil }
            let marker = b[i]
            i += 1
            // Markers without a length; the entropy-coded data starts after SOS.
            guard marker != 0xD9, marker != 0xDA else { return nil }
            if marker == 0x01 || (0xD0...0xD7).contains(marker) { continue }
            let length = Int(b[i]) << 8 | Int(b[i + 1])
            guard length >= 2, i + length <= b.count else { return nil }
            if [0xC0, 0xC1, 0xC2].contains(marker) {
                guard length >= 7 else { return nil }
                return (Int(b[i + 5]) << 8 | Int(b[i + 6]), Int(b[i + 3]) << 8 | Int(b[i + 4]))
            }
            i += length
        }
        return nil
    }
}
