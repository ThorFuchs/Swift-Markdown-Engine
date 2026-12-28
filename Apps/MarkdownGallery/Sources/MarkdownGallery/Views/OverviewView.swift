// SPDX-License-Identifier: Apache-2.0
import MarkdownReference
import PaperAndGlass
import SwiftUI

/// Everything at a glance: each chapter with the shortest form of its entries.
struct OverviewView: View {
    let model: GalleryModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Markdown at a glance").font(.largeTitle.weight(.semibold))
                    Text("Choose a line to see it live, change it and copy it.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").paperCard()
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300), spacing: Spacing.l, alignment: .top)],
                    alignment: .leading, spacing: Spacing.l
                ) {
                    ForEach(model.reference.chapters) { ChapterCard(model: model, chapter: $0) }
                }
                origins
            }
            .padding(Spacing.xxl)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(uiColor: .systemGroupedBackground))
        #endif
    }

    private var origins: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("How far it carries").font(TextRole.cardTitle)
            ForEach(Origin.allCases, id: \.self) { origin in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                    OriginBadge(origin: origin)
                    Text(origin.explanation).font(TextRole.detail).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct ChapterCard: View {
    let model: GalleryModel
    let chapter: Reference.Chapter

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label(chapter.title, systemImage: chapter.symbol).font(TextRole.cardTitle)
            Text(chapter.summary).font(TextRole.detail).foregroundStyle(.secondary)
            Divider()
            ForEach(chapter.entries) { entry in
                Button { model.page = .entry(entry.id) } label: {
                    EntryLabel(entry: entry).padding(.vertical, Spacing.hairline)
                }
                .buttonStyle(.plain)
                .help(entry.summary)
            }
        }
        .paperCard()
    }
}
