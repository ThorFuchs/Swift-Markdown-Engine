// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
#endif

private func rasterData(width: Int = 240, height: Int = 120,
                        type: UTType = .png) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 0.95, green: 0.02, blue: 0.02, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData,
        type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@Test @MainActor func rasterAdmissionBoundsAndAcceptsOnlyStillPNGJPEG() throws {
    let png = try NativeRasterImage(data: rasterData())
    #expect(png.pixelSize.width == 240 && png.pixelSize.height == 120)
    #expect(png.decodedBytes > 0)
    let jpeg = try NativeRasterImage(data: rasterData(type: .jpeg))
    #expect(jpeg.pixelSize == png.pixelSize)
    #expect(throws: NativeImageAdmissionError.encodedBudget) {
        try NativeRasterImage(data: Data())
    }
    #expect(throws: NativeImageAdmissionError.encodedBudget) {
        try NativeRasterImage(data: Data(count: 8 * 1024 * 1024 + 1))
    }
    #expect(throws: NativeImageAdmissionError.unsupportedFormat) {
        try NativeRasterImage(data: Data("<svg/>".utf8))
    }
    let oversized = try rasterData(width: 8193, height: 1)
    #expect(throws: NativeImageAdmissionError.invalidDimensions) {
        try NativeRasterImage(data: oversized)
    }
    let gif = try rasterData(width: 8, height: 8, type: .gif)
    #expect(throws: NativeImageAdmissionError.unsupportedFormat) {
        try NativeRasterImage(data: gif)
    }
}
