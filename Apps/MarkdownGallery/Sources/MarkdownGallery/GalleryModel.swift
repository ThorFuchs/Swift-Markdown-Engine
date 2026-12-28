// SPDX-License-Identifier: Apache-2.0
public import Foundation
import MarkdownReference
import Observation

/// What the sidebar opens.
enum Page: Hashable, Sendable {
    /// Everything at a glance.
    case overview
    case playground
    case entry(Reference.Entry.ID)
}

/// What one window shows, and what a person has changed in it.
@MainActor @Observable
final class GalleryModel {
    let reference: Reference
    /// Set when the app came without its content.
    let problem: String?

    var page: Page? = .overview
    var search = ""

    /// The sources that a person has changed, by example.
    private(set) var drafts: [Reference.Example.ID: String] = [:]

    var playground: String {
        didSet { defaults.set(playground, forKey: Keys.playground) }
    }
    /// The name of the reading style.
    var styleName: String {
        didSet { defaults.set(styleName, forKey: Keys.style) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let playground = "playground"
        static let style = "style"
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        do {
            reference = try Reference.bundled()
            problem = nil
        } catch {
            reference = .empty
            problem = String(describing: error)
        }
        playground = defaults.string(forKey: Keys.playground) ?? Self.starter
        styleName = defaults.string(forKey: Keys.style) ?? ReadingStyle.standard.name
    }

    var style: ReadingStyle { ReadingStyle.named(styleName) }

    /// The entry that the page shows.
    var entry: Reference.Entry? {
        if case .entry(let id) = page { reference.entry(id) } else { nil }
    }

    // MARK: Examples

    func source(of example: Reference.Example) -> String { drafts[example.id] ?? example.source }

    func setSource(_ source: String, of example: Reference.Example) {
        drafts[example.id] = source == example.source ? nil : source
    }

    func isChanged(_ example: Reference.Example) -> Bool { drafts[example.id] != nil }

    func reset(_ example: Reference.Example) { drafts[example.id] = nil }

    func openInPlayground(_ source: String) {
        playground = source
        page = .playground
    }

    // MARK: Going through the entries

    /// Opens the entry before or after the current one.
    func step(by offset: Int) {
        let entries = reference.entries
        guard let position = entries.firstIndex(where: { $0.id == entry?.id }) else {
            page = entries.first.map { .entry($0.id) }
            return
        }
        let next = position + offset
        if entries.indices.contains(next) { page = .entry(entries[next].id) }
    }

    static let starter = """
        # Try it here

        Write **Markdown** on one side and read it on the other.

        - [x] Change something
        - [ ] Copy the result

        | Syntax | Meaning |
        | :--- | :--- |
        | `*word*` | *italic* |
        | `**word**` | **bold** |

        $$
        e^{i\\pi} + 1 = 0
        $$

        """
}
