// SPDX-License-Identifier: Apache-2.0
@testable import SwiftUIMDCore
import Testing

private typealias FontRoster = SemanticStyleContract.ResolvedThemeFont

// Unit seam at the already-computed typography boundary. No actual
// installed Apple face, saved theme or native ink is inferred.
private func fontPlanValue(_ font: FontRoster, size: Double = 25,
    weight: Int = 700, slant: SemanticStyleContract.StyleFontSlant = .italic
) -> SemanticTypographyValue {
    .init(font: font, logicalFontPixels: size, weight: weight, slant: slant)
}

@Test func nr09bNativeFontPlanMapsClosedNamedRosterAndFallbacks() throws {
    let roster: [(FontRoster, String, SemanticNativeFontFamily)] = [
        (.georgia, "Georgia", .systemSerif),
        (.helveticaNeue, "Helvetica Neue", .systemSans),
        (.menlo, "Menlo", .systemMonospaced),
        (.avenirNext, "Avenir Next", .systemSans),
        (.timesNewRoman, "Times New Roman", .systemSerif),
        (.arial, "Arial", .systemSans)
    ]
    for (font, name, fallback) in roster {
        let value = fontPlanValue(font)
        let installed = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: [name]))
        let missing = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: ["Unrelated"]))
        #expect(installed.requested == value && missing.requested == value)
        #expect(installed.family == .named(name))
        #expect(installed.fallbackFamily == fallback && !installed.usedFamilyFallback)
        #expect(missing.family == fallback && missing.usedFamilyFallback)
        #expect(missing.fallbackFamily == fallback)
    }
}

@Test func nr09bNativeFontPlanGenericDesignsDoNotDependOnNamedInventory() throws {
    let roster: [(FontRoster, SemanticNativeFontFamily)] = [
        (.systemSans, .systemSans), (.sansSerif, .systemSans),
        (.serif, .systemSerif), (.monospace, .systemMonospaced)
    ]
    for (font, design) in roster {
        let value = fontPlanValue(font)
        let a = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: []))
        let b = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: ["Georgia", "Menlo"]))
        #expect(a == b)
        #expect(a.family == design && a.fallbackFamily == design && !a.usedFamilyFallback)
    }
}

@Test func nr09bNativeFontPlanPreservesOnceScaledSizeWeightAndSlant() throws {
    for size in [5.1, 17.5, 25, 40, 172.8] {
        for weight in [400, 500, 600, 700, 900] {
            let value = fontPlanValue(.menlo, size: size, weight: weight, slant: .italic)
            let plan = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: []))
            #expect(plan.pointSize == size)
            #expect(plan.requested.weight == weight && plan.requested.slant == .italic)
        }
    }
    for size in [0.0, -1.0, Double.infinity, Double.nan] {
        #expect(SemanticNativeFontPlan.resolve(fontPlanValue(.georgia, size: size), availableFamilies: []) == nil)
    }
    #expect(SemanticNativeFontPlan.resolve(fontPlanValue(.georgia, weight: 123), availableFamilies: []) == nil)
}

@Test func ds01NamedFamilyTakesThePlaceOfTheVocabularyName() throws {
    let value = SemanticTypographyValue(font: .serif, family: "Literata", logicalFontPixels: 17, weight: 400,
                                        slant: .normal)
    let installed = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: ["Literata"]))
    #expect(installed.family == .named("Literata") && !installed.usedFamilyFallback)
    let missing = try #require(SemanticNativeFontPlan.resolve(value, availableFamilies: []))
    #expect(missing.family == .systemSerif && missing.fallbackFamily == .systemSerif && missing.usedFamilyFallback)
}
