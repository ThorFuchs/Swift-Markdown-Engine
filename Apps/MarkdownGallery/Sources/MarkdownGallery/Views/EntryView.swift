// SPDX-License-Identifier: Apache-2.0
import MarkdownReference
import PaperAndGlass
import SwiftHighlightEditor
import SwiftUI

/// One entry: what to write, examples to change, what goes wrong, and who understands it.
struct EntryView: View {
    let model: GalleryModel
    let entry: Reference.Entry

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xxl) {
                    header
                    ForEach(entry.examples) { example in
                        ExampleCard(model: model, example: example, scroll: scroll)
                    }
                    if let pitfall = entry.pitfall { PitfallView(text: pitfall) }
                    SupportView(entry: entry)
                    if !entry.related.isEmpty { related }
                }
                .padding(Spacing.xxl)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(entry.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(uiColor: .systemGroupedBackground))
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text(entry.syntax)
                    .font(.title2.monospaced().weight(.semibold))
                    .textSelection(.enabled)
                    .accessibilityLabel("Syntax: \(entry.syntax)")
                OriginBadge(origin: entry.origin)
            }
            Text(entry.summary)
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var related: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("See also").font(TextRole.cardTitle)
            ForEach(entry.related.compactMap(model.reference.entry)) { other in
                Button { model.page = .entry(other.id) } label: { EntryLabel(entry: other) }
                    .buttonStyle(.plain)
            }
        }
    }
}

/// The title of an entry with its syntax.
struct EntryLabel: View {
    let entry: Reference.Entry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(entry.title).lineLimit(1)
            Spacer(minLength: Spacing.s)
            Text(entry.syntax)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .layoutPriority(-1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct OriginBadge: View {
    let origin: Origin

    var body: some View {
        Text(origin.title)
            .font(TextRole.annotation.weight(.medium))
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.hairline)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: .capsule)
            .help(origin.explanation)
            .accessibilityHint(origin.explanation)
    }

    private var tint: Color {
        switch origin {
        case .commonmark: .green
        case .gfm: .blue
        case .common: .indigo
        case .here: .orange
        case .dialect: .gray
        }
    }
}

/// The source on one side and what the engine makes of it on the other, or below it where there is less room.
private struct ExampleCard: View {
    let model: GalleryModel
    let example: Reference.Example
    let scroll: ScrollViewProxy
    @State private var isWide = true
    @Environment(\.colorScheme) private var colorScheme

    private var source: Binding<String> {
        Binding { model.source(of: example) } set: { model.setSource($0, of: example) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(example.title).font(TextRole.cardTitle)
                Spacer()
                if model.isChanged(example) {
                    Button("Reset", systemImage: "arrow.uturn.backward") { model.reset(example) }
                        .help("Bring back the original example")
                }
                Button("Open in Playground", systemImage: "pencil.and.scribble") {
                    model.openInPlayground(source.wrappedValue)
                }
                .help("Go on with this source in the playground")
                CopyButton(text: source.wrappedValue)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            let layout = isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                SourceEditor(text: source, fitsContent: true)
                    .padding(.vertical, Spacing.s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(SourceEditor.background)
                Divider()
                ResultView(source: source.wrappedValue, style: model.style, scroll: scroll)
                    .padding(Spacing.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(model.style.paper(for: colorScheme))
            }
            .fixedSize(horizontal: false, vertical: true)
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
            .paper(cornerRadius: Radius.card)
            if let note = example.note {
                Text(note).font(TextRole.detail).foregroundStyle(.secondary)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 620 } action: { isWide = $0 }
    }
}

private struct PitfallView: View {
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard()
        .accessibilityElement(children: .combine)
    }
}

/// Which programs understand the entry.
private struct SupportView: View {
    let entry: Reference.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Who understands it").font(TextRole.cardTitle)
            Text(entry.origin.explanation).font(TextRole.detail).foregroundStyle(.secondary)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.l, verticalSpacing: Spacing.s) {
                ForEach(Program.allCases, id: \.self) { program in
                    let support = entry.support(in: program)
                    GridRow {
                        Text(program.title)
                        Label(support.level.title, systemImage: symbol(support.level))
                            .foregroundStyle(tint(support.level))
                        Text(support.note ?? "")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(TextRole.detail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .paperCard()
        }
    }

    private func symbol(_ level: Support.Level) -> String {
        switch level {
        case .yes: "checkmark.circle.fill"
        case .partly: "circle.lefthalf.filled"
        case .no: "xmark.circle"
        }
    }

    private func tint(_ level: Support.Level) -> Color {
        switch level {
        case .yes: .green
        case .partly: .orange
        case .no: .secondary
        }
    }
}
