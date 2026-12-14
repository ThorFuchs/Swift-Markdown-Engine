// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
#if canImport(CryptoKit)
import CryptoKit
#endif

/// NR10.5 R2a: portable SHA-256 (FIPS 180-4) for content-derived revisions.
/// Core has no crypto dependency and stays portable to Linux; this is an
/// identity digest, not a security boundary or a signature.
package enum SHA256Digest {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    /// Performance review P1-4: Apple platforms use CryptoKit's hardware-
    /// accelerated SHA-256 (identical digests); the portable implementation
    /// below serves Linux and the test of their agreement.
    package static func hash(_ message: [UInt8]) -> [UInt8] {
        #if canImport(CryptoKit)
        return Array(SHA256.hash(data: message))
        #else
        return portableHash(message)
        #endif
    }

    package static func portableHash(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                           0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        let bitLength = UInt64(message.count) &* 8
        let padded = (message.count + 9 + 63) / 64 * 64
        var data = [UInt8](repeating: 0, count: padded)
        data.replaceSubrange(0..<message.count, with: message)
        data.withUnsafeMutableBufferPointer { buffer in
            buffer[message.count] = 0x80
            for index in 0..<8 {
                buffer[padded - 1 - index] = UInt8(truncatingIfNeeded: bitLength >> UInt64(index * 8))
            }
        }
        var w = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: data.count, by: 64) {
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = UInt32(data[j]) << 24 | UInt32(data[j + 1]) << 16 |
                    UInt32(data[j + 2]) << 8 | UInt32(data[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let choose = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ choose &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let majority = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ majority
                hh = g; g = f; f = e; e = d &+ t1
                d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
            h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
        }
        return h.flatMap { value in (0..<4).map { UInt8(truncatingIfNeeded: value >> UInt32(24 - $0 * 8)) } }
    }

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
}

/// NR10.5 R2a: an unambiguous, length-delimited encoding of every input that
/// determines a prepared document. The revision is a version 8 UUID built
/// from the first 128 bits of its SHA-256 (122 bits of digest).
package struct ContentRevisionEncoder {
    private var bytes: [UInt8] = []

    package init() {}

    package var bytesSoFar: [UInt8] { bytes }

    package mutating func append(bytes value: [UInt8]) {
        append(integer: UInt64(value.count))
        bytes += value
    }

    package mutating func append(integer value: UInt64) {
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    package mutating func append(optional value: Int?) {
        if let value {
            bytes.append(1)
            append(integer: UInt64(bitPattern: Int64(value)))
        } else {
            bytes.append(0)
        }
    }

    /// The full SHA-256 of everything appended so far.
    package var digest: [UInt8] { SHA256Digest.hash(bytes) }

    package var revision: UUID {
        var digest = Array(SHA256Digest.hash(bytes).prefix(16))
        digest[6] = (digest[6] & 0x0f) | 0x80
        digest[8] = (digest[8] & 0x3f) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6],
            digest[7], digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14],
            digest[15]))
    }
}

extension MarkdownPreparer {
    /// Bumped whenever the projection from a SwiftGFM parse to
    /// `PreparedMarkdownDocument` changes for the same input.
    static let profileVersion = "swiftuimd.prepared/2"

    /// NR10.5 R2a: identical parse input gives the identical revision, so
    /// prepared values, plans and artwork are shared across re-preparation,
    /// views and documents; different input gives a different revision.
    /// A `MarkdownDocument` is only produced by SwiftGFM's own parse, so the
    /// source, configuration and math profile determine its tree within one
    /// process (one linked SwiftGFM). Revisions are process-scoped identities,
    /// not persistent keys.
    static func revision(for parsed: MarkdownDocument) -> UUID {
        revision(source: parsed.source, profile: profile(of: parsed),
                 containsTablesWithoutMath: parsed.containsTablesWithoutMath)
    }

    /// The revision a whole-document parse of `source` under `profile` has;
    /// shared by the windowed re-preparation (P1-3).
    static func revision(source: String, profile: [UInt8], containsTablesWithoutMath: Bool) -> UUID {
        var encoder = ContentRevisionEncoder()
        encoder.append(bytes: Array(profileVersion.utf8))
        encoder.append(bytes: Array(source.utf8))
        encoder.append(bytes: profile)
        encoder.append(integer: containsTablesWithoutMath ? 1 : 0)
        return encoder.revision
    }

    /// The configuration and math profile; part of the revision and of every
    /// block content key. Whole-document facts (such as whether the document
    /// contains a table) are not: they would change every block's key.
    static func profile(of parsed: MarkdownDocument) -> [UInt8] {
        var encoder = ContentRevisionEncoder()
        encoder.append(bytes: Array(profileVersion.utf8))
        let configuration = parsed.configuration
        encoder.append(integer: UInt64(configuration.extensions.rawValue))
        encoder.append(integer: UInt64(configuration.options.rawValue))
        encoder.append(optional: configuration.width)
        encoder.append(optional: configuration.limits.maximumInputUTF8Bytes)
        encoder.append(optional: configuration.limits.maximumASTNodes)
        encoder.append(optional: configuration.limits.maximumASTDepth)
        encoder.append(integer: parsed.mathRecognitionEnabled ? 1 : 0)
        encoder.append(integer: parsed.tableMathPolicy == .decodedCellContent ? 1 : 0)
        return encoder.bytesSoFar
    }
}
