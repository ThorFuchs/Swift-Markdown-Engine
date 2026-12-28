// SPDX-License-Identifier: Apache-2.0
import MarkdownReference
import MarkdownSemantics
import PaperAndGlass
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDDiagrams

/// A Markdown source drawn by the engine. While somebody types, the last version stays until the next is ready.
///
/// It has the height of its content. The owner scrolls, and passes its `ScrollViewProxy` so that footnotes and links
/// to headings can move there.
struct ResultView: View {
    let source: String
    let style: ReadingStyle
    var scroll: ScrollViewProxy?

    @State private var shown: Shown?
    @State private var problem: String?
    @State private var guide = Guide()
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(TextRole.detail)
                    .foregroundStyle(.secondary)
            }
            if let shown {
                if !shown.document.fields.isEmpty { FieldsView(fields: shown.document.fields) }
                MarkdownView(document: shown.document.prepared, style: style.snapshot, links: guide, navigator: guide)
                    .markdownEngineCatalog(style.engines)
                    .markdownSpecialContentAdmission(.standardWithDiagrams)
                    .markdownCodeThemes(light: style.lightCode, dark: style.darkCode)
                    .nativeImageResources(shown.pictures)
                    .markdownTextSelection()
                    // In a height given from outside, formulas and diagrams would shrink first.
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: source) { await read() }
        .onChange(of: shown?.document.prepared.revision, initial: true) { connect() }
    }

    private func read() async {
        // The first version comes at once, later ones a moment after the last keystroke.
        if shown != nil { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return }
        do {
            let document = try await Self.document(source)
            guard !Task.isCancelled else { return }
            shown = Shown(document: document, pictures: Self.pictures(for: document))
            problem = nil
        } catch {
            if !Task.isCancelled { problem = "This text can’t be shown: \(error)" }
        }
    }

    private func connect() {
        guide.headings = shown?.document.headings ?? [:]
        guide.open = { openURL($0) }
        guide.reveal = { block in
            withAnimation { scroll?.scrollTo(NativeSemanticAnchor(blockID: block), anchor: .top) }
        }
    }

    @concurrent private nonisolated static func document(_ source: String) async throws -> ReadDocument {
        try ReadDocument(source)
    }

    /// The pictures of the reference. The app loads no others, and the view shows their text instead.
    private static func pictures(for document: ReadDocument) -> NativeImageResources? {
        var images: [MarkdownImageResourceKey: NativeRasterImage] = [:]
        for name in document.pictures {
            guard let data = Reference.image(at: name), let key = MarkdownImageResourceKey(name),
                let image = try? NativeRasterImage(data: data)
            else { continue }
            images[key] = image
        }
        return images.isEmpty ? nil : NativeImageResources(source: document.prepared.source, images: images)
    }

    private struct Shown {
        let document: ReadDocument
        let pictures: NativeImageResources?
    }
}

/// Decides which links work: web and mail addresses open outside, names of headings and footnotes scroll.
@MainActor
final class Guide: NativeLinkAuthority, NativeDocumentNavigator {
    var headings: [String: PreparedNodeID] = [:]
    var open: (URL) -> Void = { _ in }
    var reveal: (PreparedNodeID) -> Void = { _ in }

    func admits(_ link: SemanticLinkOccurrence) -> Bool {
        if link.destination.hasPrefix("#") { return true }
        return ["http", "https", "mailto"].contains(link.url?.scheme?.lowercased())
    }

    func activate(_ link: SemanticLinkOccurrence) {
        if link.destination.hasPrefix("#") {
            let name = String(link.destination.dropFirst())
            if let block = headings[name.removingPercentEncoding ?? name] { reveal(block) }
        } else if let url = link.url {
            open(url)
        }
    }

    func reveal(_ request: NativeSemanticNavigationRequest) { reveal(request.anchor.blockID) }
}

/// The front matter, which isn't part of the text.
private struct FieldsView: View {
    let fields: [FrontMatter.Field]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.xxs) {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                GridRow {
                    Text(field.key).foregroundStyle(.secondary)
                    Text(field.value)
                }
            }
        }
        .font(TextRole.detail)
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: Radius.inset))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Front matter")
    }
}
