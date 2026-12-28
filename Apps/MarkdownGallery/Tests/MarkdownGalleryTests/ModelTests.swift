// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownReference
import Testing

@testable import MarkdownGallery

@MainActor @Suite struct ModelTests {
    private func model() throws -> GalleryModel {
        let name = "MarkdownGalleryTests-\(UUID().uuidString)"
        return GalleryModel(defaults: try #require(UserDefaults(suiteName: name)))
    }

    @Test func draftsComeAndGo() throws {
        let model = try model()
        let example = try #require(model.reference.entries.first?.examples.first)
        #expect(model.problem == nil && !model.isChanged(example))
        model.setSource("Changed", of: example)
        #expect(model.source(of: example) == "Changed" && model.isChanged(example))
        model.setSource(example.source, of: example)
        #expect(!model.isChanged(example))
        model.setSource("Again", of: example)
        model.reset(example)
        #expect(model.source(of: example) == example.source)
    }

    @Test func steppingStaysInTheReference() throws {
        let model = try model()
        let entries = model.reference.entries
        model.step(by: 1)
        #expect(model.entry == entries.first)
        model.step(by: -1)
        #expect(model.entry == entries.first)
        model.step(by: 1)
        #expect(model.entry == entries[1])
        model.page = .entry(try #require(entries.last).id)
        model.step(by: 1)
        #expect(model.entry == entries.last)
    }

    @Test func theChoiceIsKept() throws {
        let name = "MarkdownGalleryTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = GalleryModel(defaults: defaults)
        first.styleName = "Technical"
        first.openInPlayground("# Mine")
        #expect(first.page == .playground)
        let second = GalleryModel(defaults: defaults)
        #expect(second.style.name == "Technical" && second.playground == "# Mine")
    }

    @Test func everyStyleResolves() {
        #expect(Set(ReadingStyle.all.map(\.name)).count == ReadingStyle.all.count)
        for style in ReadingStyle.all { #expect(style.snapshot != nil, "\(style.name)") }
        #expect(ReadingStyle.named("No such style").name == ReadingStyle.standard.name)
    }
}
