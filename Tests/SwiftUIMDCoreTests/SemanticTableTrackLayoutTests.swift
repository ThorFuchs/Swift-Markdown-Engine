// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore
import Testing

private func closeTracks(_ a: [Double], _ b: [Double]) -> Bool {
    guard a.count == b.count else { return false }
    return zip(a, b).allSatisfy { abs($0.0 - $0.1) < 0.000001 }
}

@Test func nr09bTableTracksExpandSharedColumnsAndConserveOuterRules() throws {
    let candidate = SemanticTableTrackLayout.resolve(width: .fillAvailable,
        availableWidth: 302, preferredColumnWidths: [60, 80, 100],
        minimumColumnWidths: [32, 32, 32], ruleWidth: 1)
    let layout = try #require(candidate)
    #expect(layout.viewportWidth == 302 && layout.contentWidth == 302)
    #expect(layout.ruleWidth == 1)
    #expect(closeTracks(layout.columnWidths, [80, 100, 120]))
    #expect(closeTracks(layout.columnOrigins, [1, 81, 181]))
    #expect(!layout.requiresHorizontalScroll)
    #expect(abs(layout.columnWidths.reduce(0,+) + 2 - layout.contentWidth) < 0.000001)
}

@Test func nr09bTableTracksShrinkProportionallyAboveMinimaAndRespectMeasure() throws {
    let candidate = SemanticTableTrackLayout.resolve(width: .maximumLogicalPixels(202),
        availableWidth: 500, preferredColumnWidths: [80, 140, 180],
        minimumColumnWidths: [40, 60, 100], ruleWidth: 1)
    let minimum = try #require(candidate)
    #expect(minimum.viewportWidth == 202 && minimum.contentWidth == 202)
    #expect(closeTracks(minimum.columnWidths, [40, 60, 100]))
    #expect(!minimum.requiresHorizontalScroll)

    let mid = try #require(SemanticTableTrackLayout.resolve(width: .maximumLogicalPixels(302),
        availableWidth: 500, preferredColumnWidths: [80, 140, 180],
        minimumColumnWidths: [40, 60, 100], ruleWidth: 1))
    #expect(mid.viewportWidth == 302 && mid.contentWidth == 302)
    #expect(closeTracks(mid.columnWidths, [60, 100, 140]))
    #expect(closeTracks(mid.columnOrigins, [1, 61, 161]))
    #expect(!mid.requiresHorizontalScroll)

    let exact = try #require(SemanticTableTrackLayout.resolve(width: .fillAvailable,
        availableWidth: 402, preferredColumnWidths: [80, 140, 180],
        minimumColumnWidths: [40, 60, 100], ruleWidth: 1))
    #expect(closeTracks(exact.columnWidths, [80, 140, 180]))
    #expect(!exact.requiresHorizontalScroll)
}

@Test func nr09bTableTracksKeepAllMinimaWhenViewportIsNarrowerAndNeverTruncateColumns() throws {
    let candidate = SemanticTableTrackLayout.resolve(width: .maximumLogicalPixels(160),
        availableWidth: 90, preferredColumnWidths: [90, 90, 90],
        minimumColumnWidths: [32, 32, 32], ruleWidth: 1)
    let narrow = try #require(candidate)
    #expect(narrow.viewportWidth == 90 && narrow.contentWidth == 98)
    #expect(closeTracks(narrow.columnWidths, [32, 32, 32]))
    #expect(closeTracks(narrow.columnOrigins, [1, 33, 65]))
    #expect(narrow.requiresHorizontalScroll)

    let cap = try #require(SemanticTableTrackLayout.resolve(width: .maximumLogicalPixels(160),
        availableWidth: 640, preferredColumnWidths: [140, 180],
        minimumColumnWidths: [100, 100], ruleWidth: 1))
    #expect(cap.viewportWidth == 160 && cap.contentWidth == 202)
    #expect(closeTracks(cap.columnWidths, [100, 100]))
    #expect(cap.requiresHorizontalScroll)

    let exactMinimum = try #require(SemanticTableTrackLayout.resolve(width: .fillAvailable,
        availableWidth: 98, preferredColumnWidths: [32, 32, 32],
        minimumColumnWidths: [32, 32, 32], ruleWidth: 1))
    #expect(!exactMinimum.requiresHorizontalScroll)
    #expect(exactMinimum.contentWidth == 98)
}

@Test func nr09bTableTracksRejectInvalidInputsAndEnforceExplicitBudget() throws {
    func resolve(_ available: Double, _ preferred: [Double], _ minimum: [Double],
        width: SemanticTableWidthRequest = .fillAvailable, rule: Double = 1) -> SemanticTableTrackLayout? {
        SemanticTableTrackLayout.resolve(width: width, availableWidth: available,
            preferredColumnWidths: preferred, minimumColumnWidths: minimum, ruleWidth: rule)
    }
    // Require a genuine positive control before testing refusal.
    let control = try #require(resolve(100, [50], [32]))
    #expect(closeTracks(control.columnWidths, [98]))
    for value in [Double.nan, .infinity, -.infinity, -1, 0,
                  SemanticTableTrackLayout.maximumExtent + 1] {
        #expect(resolve(value, [50], [32]) == nil)
    }
    #expect(resolve(100, [], []) == nil)
    #expect(resolve(100, [50, 60], [32]) == nil)
    #expect(resolve(100, [31], [32]) == nil)
    #expect(resolve(100, [.nan], [32]) == nil)
    #expect(resolve(100, [50], [.infinity]) == nil)
    #expect(resolve(100, [50], [0]) == nil)
    #expect(resolve(100, [50], [32], width: .legacyIntrinsic) == nil)
    #expect(resolve(100, [50], [32], width: .maximumLogicalPixels(0)) == nil)
    #expect(resolve(100, [50], [32], width: .maximumLogicalPixels(.infinity)) == nil)
    #expect(resolve(100, [50], [32], rule: -.infinity) == nil)
    #expect(resolve(100, [50], [32], rule: 0) == nil)
    #expect(resolve(100, [50], [32], rule: 50) == nil)
    let limit = SemanticTableTrackLayout.maximumColumns
    #expect(resolve(100, Array(repeating: 32, count: limit + 1),
                   Array(repeating: 32, count: limit + 1)) == nil)
    #expect(resolve(100, [40_000, 40_000], [40_000, 40_000]) == nil)
    #expect(resolve(100, [40_000, 40_000], [32, 32]) == nil)
    let admitted = try #require(resolve(100, Array(repeating: 32, count: limit),
        Array(repeating: 32, count: limit)))
    #expect(admitted.columnWidths.count == limit)
    #expect(admitted.requiresHorizontalScroll)
    #expect(admitted.contentWidth == Double(limit * 32 + 2))
}
