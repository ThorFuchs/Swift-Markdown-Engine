// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore
import Testing

@Test func attachmentMetricsUsePositiveDescentAndExplicitBaseline() throws {
    let m = try #require(InlineAttachmentMetrics(width: 40, ascent: 22, descent: 8))
    #expect(m.height == 30)
    #expect(m.baselineOffset == -8)
    let scaled = try #require(m.scaled(by: 1.5))
    #expect(scaled.width == 60)
    #expect(scaled.ascent == 33)
    #expect(scaled.descent == 12)
    #expect(scaled.height == 45)
}

@Test func attachmentMetricsRejectNonFiniteAndUnboundedGeometry() throws {
    #expect(InlineAttachmentMetrics(width: 0, ascent: 10, descent: 0) == nil)
    #expect(InlineAttachmentMetrics(width: .nan, ascent: 10, descent: 0) == nil)
    #expect(InlineAttachmentMetrics(width: 10, ascent: .infinity, descent: 0) == nil)
    #expect(InlineAttachmentMetrics(width: 10, ascent: 10, descent: -1) == nil)
    #expect(InlineAttachmentMetrics(width: 10, ascent: -1, descent: 10) == nil)
    #expect(InlineAttachmentMetrics(width: 10, ascent: 0, descent: 0) == nil)
    #expect(InlineAttachmentMetrics(width: 1025, ascent: 10, descent: 0) == nil)
    #expect(InlineAttachmentMetrics(width: 10, ascent: 900, descent: 200) == nil)
    let m = try #require(InlineAttachmentMetrics(width: 512, ascent: 10, descent: 0))
    #expect(m.scaled(by: 3) == nil)
    #expect(m.scaled(by: .infinity) == nil)
    #expect(m.scaled(by: 0) == nil)
}

@Test func zeroAscentAndZeroDescentAreValidIndependently() throws {
    let above = try #require(InlineAttachmentMetrics(width: 12, ascent: 15, descent: 0))
    let below = try #require(InlineAttachmentMetrics(width: 12, ascent: 0, descent: 15))
    #expect(above.height == below.height)
    #expect(above.baselineOffset == 0)
    #expect(below.baselineOffset == -15)
}
