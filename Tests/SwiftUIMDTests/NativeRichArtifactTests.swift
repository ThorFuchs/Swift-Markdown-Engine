// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing

private func testPDF(width: CGFloat = 40, height: CGFloat = 30) throws -> Data {
    let buffer = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: buffer as CFMutableData))
    var box = CGRect(x: 0, y: 0, width: width, height: height)
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 3, y: 4, width: 30, height: 20))
    context.endPDFPage()
    context.closePDF()
    return buffer as Data
}

@Test @MainActor func admittedPDFMapsRealTopBaselineToAttachmentMetrics() throws {
    let request = try #require(RichArtifactRequest(content: .init(kind: .mathInline, source: "x")))
    let art = try NativeRichPDF(request: request, pdf: testPDF(), width: 40, height: 30, baseline: 22)
    let m = try #require(art.inlineMetrics)
    #expect(m.width == 40)
    #expect(m.ascent == 22)
    #expect(m.descent == 8)
    let attachment = try art.inlineAttachment(label: "x")
    #expect(attachment.metrics == m)
    #expect(attachment.accessibilityLabel == "x")
}

@Test @MainActor func invalidPDFAndDisplayInlineConfusionAreRejected() throws {
    let request = try #require(RichArtifactRequest(content: .init(kind: .mathDisplay, source: "x")))
    let pdf = try testPDF()
    #expect(throws: RichArtifactError.invalidArtwork) {
        try NativeRichPDF(request: request, pdf: Data([0]), width: 40, height: 30, baseline: 22)
    }
    #expect(throws: RichArtifactError.invalidArtwork) {
        try NativeRichPDF(request: request, pdf: pdf, width: 40, height: 30, baseline: 31)
    }
    let art = try NativeRichPDF(request: request, pdf: pdf, width: 40, height: 30, baseline: 30)
    #expect(art.inlineMetrics == nil)
    #expect(throws: RichArtifactError.invalidInlineMetrics) { try art.inlineAttachment(label: "x") }
}
