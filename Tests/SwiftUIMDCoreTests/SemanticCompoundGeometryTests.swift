// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private typealias CC = SemanticStyleContract

private func compoundSelection(profile: CC.ThemeRoleProfile = .markdownV2,
    mode: CC.ResolvedThemeColorMode = .light, percent: Int = 100,
    explicitTaskGap: Bool = true, nestedAfter: Double? = nil,
    explicitQuote: Bool = false) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> CC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> CC.ResolvedLength { .init(value: n, unit: .rem)! }
    func color(_ hex: String) -> CC.ResolvedThemeColor { .init(hex: hex)! }
    let leading = CC.ResolvedLeading(ratio: 1.5)!
    func resolved(_ mode: CC.ResolvedThemeColorMode) -> CC.ResolvedThemeMode {
        let dark = mode == .dark
        let paper = color(dark ? "#101010" : "#FFFFFF")
        let ink = color(dark ? "#EEEEEE" : "#111111")
        let accent = color(dark ? "#99BBDD" : "#225577")
        let styles: [CC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .georgia, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .quote: return .init(role: role, foreground: color("#336644"),
                surface: explicitQuote ? .linearTwoStop(paper, accent, degrees: -35) : nil,
                layout: .init(before: rem(0.5), after: px(0)))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .orderedList: return .init(role: role, layout: .init(
                before: px(0), after: rem(0.75), indent: rem(2.5), markerPosition: .inside))
            case .unorderedList: return .init(role: role, layout: .init(after: nestedAfter.map(px)))
            case .listItem: return .init(role: role, font: .arial, foreground: color("#663311"),
                layout: .init(itemSpacing: rem(0.5)))
            case .taskListItem: return .init(role: role, layout: .init(
                itemSpacing: explicitTaskGap ? px(0) : nil))
            case .unorderedMarker: return .init(role: role, marker: .circle)
            case .orderedMarker: return .init(role: role, font: .menlo, foreground: accent,
                size: px(16), text: .init(weight: .bold), marker: .upperRoman)
            case .inlineCode: return .init(role: role, font: .menlo, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent,
                layout: .init(before: px(0), after: px(8)))
            case .checkedMarker: return .init(role: role, foreground: accent, size: px(16),
                surface: .linearTwoStop(paper, accent, degrees: 45))
            case .uncheckedMarker: return .init(role: role, foreground: ink, size: px(12),
                surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: leading, measure: px(720),
                paragraphSpacing: dark ? px(24) : rem(1.25)), styles: styles)
    }
    let theme = CC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "27F4DC93-7117-45F5-9530-C4B2818F1F64")!,
        revision: 1, name: "NR09B.6a compound witness"),
        profile: profile, light: resolved(.light), dark: resolved(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: mode, adjustments: .init(textPercent: percent))
}

private func compoundInput(_ source: String) throws
    -> (PreparedDisplayDocument, BlockDisplayProjection, SemanticRoleContextIndex) {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    let block = try #require(doc.blocks.first)
    return (doc, block, SemanticRoleContextIndex(doc))
}

@Test func nr09bCompoundOrderedTasksConserveOrdinalAndExplicitMarkerRequests() throws {
    let source = "7. [x] checked\n8. [ ] unchecked\n9. ordinary\n"
    let (doc, block, context) = try compoundInput(source)
    guard case .list(let list) = block.content else { Issue.record("Expected list"); return }
    let selection = try compoundSelection(percent: 125)
    let projected = try #require(SemanticCompoundGeometry.list(block, context: context, selection: selection))
    #expect(projected.blockID == block.id && projected.role == .orderedList)
    #expect(projected.tight == list.tight)
    #expect(projected.indent == 40 && projected.markerPosition == .inside)
    #expect(projected.spacing.before == 0 && projected.spacing.after == 12)
    #expect(projected.items.map(\.id) == list.items.map(\.id))
    #expect(projected.items.map(\.childIDs) == list.items.map { $0.blocks.map(\.id) })
    #expect(projected.items.map(\.originalMarker.text) == ["7.", "8.", "9."])
    #expect(projected.items.map(\.checked) == [true, false, nil])
    #expect(projected.items.map(\.gapBefore) == [0, 0, 8])
    let checked = try #require(projected.items.first)
    let unchecked = try #require(projected.items.dropFirst().first)
    let ordinary = try #require(projected.items.last)
    #expect(checked.ordinaryMarker == nil && unchecked.ordinaryMarker == nil)
    let paper = CC.ResolvedThemeColor(hex: "#FFFFFF")!
    let accent = CC.ResolvedThemeColor(hex: "#225577")!
    let ink = CC.ResolvedThemeColor(hex: "#111111")!
    #expect(checked.taskMarker == .styled(checked: true, size: 20, foreground: accent,
        surface: .explicit(.linearTwoStop(paper, accent, degrees: 45))))
    #expect(unchecked.taskMarker == .styled(checked: false, size: 15, foreground: ink,
        surface: .explicit(.solid(paper))))
    #expect(ordinary.taskMarker == nil)
    let marker = try #require(ordinary.ordinaryMarker)
    #expect(marker.kind == .upperRoman)
    #expect(marker.typography.font == .menlo && marker.typography.logicalFontPixels == 20)
    #expect(marker.typography.weight == 700)
    #expect(marker.foreground.sourceRole == .orderedMarker && marker.foreground.color == accent)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bCompoundTaskGapDefaultsAndV1CompatibilityRemainExplicit() throws {
    let (_, block, context) = try compoundInput("7. [x] checked\n8. [ ] unchecked\n9. ordinary\n")
    let nilTask = try compoundSelection(explicitTaskGap: false)
    let modern = try #require(SemanticCompoundGeometry.list(block, context: context, selection: nilTask))
    // Pinned donor task sibling rule emits 4px when its own gap is nil.
    #expect(modern.items.map(\.gapBefore) == [0, 4, 8])
    let v1 = try compoundSelection(profile: .markdownV1)
    let legacy = try #require(SemanticCompoundGeometry.list(block, context: context, selection: v1))
    #expect(legacy.items.map(\.gapBefore) == [0, 8, 8])
    #expect(legacy.items.allSatisfy { $0.ordinaryMarker != nil })
    #expect(legacy.items.first?.taskMarker == .legacy(checked: true))
    #expect(legacy.items.dropFirst().first?.taskMarker == .legacy(checked: false))
    #expect(legacy.items.last?.taskMarker == nil)
    let (_, bullet, bulletContext) = try compoundInput("- [x] done\n- ordinary\n")
    let oldBullet = try #require(SemanticCompoundGeometry.list(bullet, context: bulletContext, selection: v1))
    #expect(oldBullet.items.first?.ordinaryMarker == nil)
    #expect(oldBullet.items.first?.taskMarker == .legacy(checked: true))
}

@Test func nr09bCompoundNestedListDefaultsDoNotEraseExplicitAfterOrScaleIndent() throws {
    let source = "8. first\n   - [x] done\n   - [ ] todo\n9. second\n"
    let (doc, block, context) = try compoundInput(source)
    guard case .list(let parent) = block.content else { Issue.record("Expected parent"); return }
    let first = try #require(parent.items.first)
    let nested = try #require(first.blocks.first { if case .list = $0.content { true } else { false } })
    let selection = try compoundSelection(explicitTaskGap: false)
    let result = try #require(SemanticCompoundGeometry.list(nested, context: context, selection: selection))
    #expect(result.blockID == nested.id && result.role == .unorderedList)
    #expect(result.indent == 24 && result.markerPosition == .outside)
    #expect(result.spacing.before == 0 && result.spacing.after == 0)
    #expect(result.items.map(\.checked) == [true, false])
    #expect(result.items.map(\.gapBefore) == [0, 4])
    for percent in [85, 135] {
        let selected = try compoundSelection(percent: percent, nestedAfter: 6)
        let explicit = try #require(SemanticCompoundGeometry.list(nested, context: context, selection: selected))
        #expect(explicit.indent == 24 && explicit.spacing.after == 6)
    }
    let (_, outer, outerContext) = try compoundInput("- first\n\n- second\n")
    let loose = try #require(SemanticCompoundGeometry.list(outer, context: outerContext, selection: selection))
    #expect(!loose.tight)
    #expect(loose.spacing.after == 20 && loose.items.map(\.gapBefore) == [0, 8])
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bCompoundQuoteOwnsSurfaceAndRailAndRejectsForeignContext() throws {
    let source = "> Intro\n>\n> > Inner\n"
    let (doc, block, context) = try compoundInput(source)
    guard case .quote(let children) = block.content else { Issue.record("Expected quote"); return }
    let selection = try compoundSelection(mode: .dark, percent: 135, explicitQuote: true)
    let result = try #require(SemanticCompoundGeometry.quote(block, context: context, selection: selection))
    let paper = CC.ResolvedThemeColor(hex: "#101010")!
    let accent = CC.ResolvedThemeColor(hex: "#99BBDD")!
    #expect(result.blockID == block.id && result.childIDs == children.map(\.id))
    #expect(result.spacing.before == 8 && result.spacing.after == 0)
    #expect(result.railWidth == 3 && result.railColor == accent)
    #expect(result.paddingStart == 16 && result.paddingEnd == 0 && result.paddingBlock == 8)
    #expect(result.surface == .explicit(.linearTwoStop(paper, accent, degrees: -35)))
    let defaultSelection = try compoundSelection(mode: .dark)
    let defaultQuote = try #require(SemanticCompoundGeometry.quote(block, context: context, selection: defaultSelection))
    #expect(defaultQuote.surface == .paletteDefault(paper))
    let inner = try #require(children.first { if case .quote = $0.content { true } else { false } })
    let innerResult = try #require(SemanticCompoundGeometry.quote(inner, context: context, selection: selection))
    #expect(innerResult.blockID == inner.id && innerResult.blockID != result.blockID)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let (_, _, foreignContext) = try compoundInput(source + "\n")
    #expect(SemanticCompoundGeometry.quote(block, context: foreignContext, selection: selection) == nil)
    #expect(SemanticCompoundGeometry.list(block, context: context, selection: selection) == nil)
    let (_, list, listContext) = try compoundInput("- one\n")
    #expect(SemanticCompoundGeometry.quote(list, context: listContext, selection: selection) == nil)
    #expect(SemanticCompoundGeometry.list(list, context: foreignContext, selection: selection) == nil)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bCompoundCompositionConservesDirectHierarchyAndFocusedContext() throws {
    let source = "# Root\n\n> Intro\n>\n> 8. first\n>    - nested\n> 9. second\n>\n> > inner\n\n| A | B |\n| --- | --- |\n| x | y |\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let index = try #require(SemanticBlockSequenceIndex.prepare(doc))
    let context = SemanticRoleContextIndex(doc)
    let selection = try compoundSelection(explicitQuote: true)
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(doc, selection: selection))

    #expect(plan.revision == doc.revision && plan.root == index.root)
    #expect(plan.selection == selection && plan.context.revision == doc.revision)
    let root = try #require(plan.sequence(plan.root))
    #expect(root.id == index.root && root.parent == nil && root.containerBlockID == nil)
    #expect(root.breadcrumbs == [index.root])
    #expect(root.blocks.map(\.id) == doc.blocks.map(\.id))

    var pending = [index.root]
    var visited = Set<SemanticBlockSequenceID>()
    var seenBlocks = Set<PreparedNodeID>()
    var quoteCount = 0
    var listCount = 0
    var leafCount = 0
    while let id = pending.popLast() {
        try #require(visited.insert(id).inserted)
        let expected = try #require(index.sequence(id))
        let actual = try #require(plan.sequence(id))
        #expect(actual.id == expected.id && actual.parent == expected.parent)
        #expect(actual.containerBlockID == expected.containerBlockID)
        #expect(actual.breadcrumbs == index.breadcrumbs(to: id))
        #expect(actual.blocks.map(\.id) == expected.blocks.map(\.id))
        for (entry, raw) in zip(actual.blocks, expected.blocks) {
            #expect(seenBlocks.insert(entry.id).inserted)
            #expect(entry.block.id == raw.id && entry.id.revision == doc.revision)
            #expect(entry.rolePath == context.rolePath(for: raw.id))
            #expect(plan.context.rolePath(for: raw.id) == entry.rolePath)
            switch (entry.content, raw.content) {
            case (.quote(let geometry, let sequence), .quote(let children)):
                quoteCount += 1
                #expect(geometry == SemanticCompoundGeometry.quote(raw, context: context, selection: selection))
                #expect(sequence == .quote(raw.id))
                #expect(index.childSequences(for: raw.id) == [sequence])
                let child = try #require(plan.sequence(sequence))
                #expect(child.blocks.map(\.id) == children.map(\.id))
                pending.append(sequence)
            case (.list(let geometry, let sequences), .list(let list)):
                listCount += 1
                #expect(geometry == SemanticCompoundGeometry.list(raw, context: context, selection: selection))
                #expect(sequences == list.items.map { .listItem($0.id) })
                #expect(sequences == index.childSequences(for: raw.id))
                for (item, sequence) in zip(list.items, sequences) {
                    let child = try #require(plan.sequence(sequence))
                    #expect(child.blocks.map(\.id) == item.blocks.map(\.id))
                }
                pending.append(contentsOf: sequences.reversed())
            case (.leaf, .quote), (.leaf, .list):
                Issue.record("A compound was incorrectly flattened or left as a leaf")
            case (.leaf, _):
                leafCount += 1
            default:
                Issue.record("Composition kind differs from the original prepared block")
            }
        }
    }
    #expect(quoteCount == 2 && listCount == 2 && leafCount > 0)
    #expect(seenBlocks.count > root.blocks.count)

    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    let quoteSequence = try #require(plan.sequence(.quote(quote.id)))
    let listEntry = try #require(quoteSequence.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(_, let items) = listEntry.content else { Issue.record("Expected ordered list"); return }
    let firstItemID = try #require(items.first)
    let item = try #require(plan.sequence(firstItemID))
    let paragraph = try #require(item.blocks.first)
    #expect(paragraph.rolePath == [.body, .quote, .orderedList, .listItem, .paragraph])
    let font = try #require(SemanticTypographyProjection.resolve(selection: plan.selection,
        rolePath: paragraph.rolePath))
    #expect(font.font == .arial)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bCompoundCompositionPreservesProfileMarkersTightnessAndLocalGeometry() throws {
    let source = "7. [x] checked\n8. [ ] unchecked\n9. ordinary\n"
    let (doc, block, context) = try compoundInput(source)
    guard case .list(let raw) = block.content else { Issue.record("Expected list"); return }
    for profile in [CC.ThemeRoleProfile.markdownV1, .markdownV2] {
        let selection = try compoundSelection(profile: profile, percent: 125)
        let plan = try #require(SemanticCompoundCompositionPlan.prepare(doc, selection: selection))
        let root = try #require(plan.sequence(plan.root))
        let entry = try #require(root.blocks.first)
        guard case .list(let geometry, let sequences) = entry.content else {
            Issue.record("Expected list geometry"); return
        }
        let direct = try #require(SemanticCompoundGeometry.list(block, context: context, selection: selection))
        #expect(geometry == direct && geometry.tight == raw.tight)
        #expect(geometry.indent == 40 && geometry.markerPosition == .inside)
        #expect(geometry.spacing.before == 0 && geometry.spacing.after == 12)
        #expect(geometry.items.map(\.checked) == [true, false, nil])
        #expect(geometry.items.map(\.originalMarker.text) == ["7.", "8.", "9."])
        #expect(geometry.items.map(\.gapBefore) == (profile == .markdownV2 ? [0, 0, 8] : [0, 8, 8]))
        #expect(sequences == raw.items.map { .listItem($0.id) })
        #expect(geometry.items.map(\.childIDs) == raw.items.map { $0.blocks.map(\.id) })
        for (item, id) in zip(raw.items, sequences) {
            let itemPlan = try #require(plan.sequence(id))
            #expect(itemPlan.containerBlockID == block.id && itemPlan.parent == root.id)
            #expect(itemPlan.blocks.map(\.id) == item.blocks.map(\.id))
            for child in itemPlan.blocks {
                let itemRole: CC.DocumentStyleRole = item.checked == nil ? .listItem : .taskListItem
                #expect(child.rolePath.starts(with: [.body, .orderedList, itemRole]))
            }
        }
        #expect(plan.selection == selection)
    }

    let (nestedDoc, nestedRoot, nestedContext) = try compoundInput("8. first\n   - [x] done\n   - [ ] todo\n9. second\n")
    guard case .list(let outer) = nestedRoot.content else { Issue.record("Expected outer list"); return }
    let first = try #require(outer.items.first)
    let nested = try #require(first.blocks.first { if case .list = $0.content { true } else { false } })
    for explicitAfter: Double? in [nil, 6] {
        let selection = try compoundSelection(nestedAfter: explicitAfter)
        let plan = try #require(SemanticCompoundCompositionPlan.prepare(nestedDoc, selection: selection))
        let item = try #require(plan.sequence(.listItem(first.id)))
        let entry = try #require(item.blocks.first { $0.id == nested.id })
        guard case .list(let geometry, _) = entry.content else { Issue.record("Expected nested list"); return }
        #expect(geometry == SemanticCompoundGeometry.list(nested, context: nestedContext, selection: selection))
        #expect(geometry.spacing.after == (explicitAfter ?? 0))
        #expect(geometry.indent == 24 && geometry.markerPosition == .outside)
    }
    let (looseDoc, _, _) = try compoundInput("- first\n\n- second\n")
    let loosePlan = try #require(SemanticCompoundCompositionPlan.prepare(looseDoc, selection: compoundSelection()))
    let looseEntry = try #require(loosePlan.sequence(loosePlan.root)?.blocks.first)
    guard case .list(let looseGeometry, _) = looseEntry.content else { Issue.record("Expected loose list"); return }
    #expect(!looseGeometry.tight)
    #expect(looseGeometry.items.map(\.gapBefore) == [0, 8])
}

@Test func nr09bCompoundCompositionRejectsForeignFocusAndRetainsAtomicFallbacks() throws {
    let source = "First[^b].\n\n| A | B |\n| --- | --- |\n| x | y |\n\n[^b]: Note.\n\n    > Nested quote.\n"
    let configuration = MarkdownConfiguration(extensions: .gfm, options: [.footnotes])
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, configuration: configuration))
    let selection = try compoundSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(doc, selection: selection))
    let root = try #require(plan.sequence(plan.root))
    #expect(root.blocks.map(\.id) == doc.blocks.map(\.id))
    let table = try #require(root.blocks.first { if case .table = $0.block.content { true } else { false } })
    let note = try #require(root.blocks.last)
    // NR09B.6c.4: the validated root-suffix definition is a numbered
    // endnote with its retained body sequence; the table stays atomic.
    guard case .leaf = table.content, case .endnote(let number, let noteSequence) = note.content,
          case .deferred(let preview) = note.block.content, preview.kind == .footnote else {
        Issue.record("Table must stay atomic; the actual definition must be an admitted endnote"); return
    }
    #expect(number == 1 && noteSequence == .footnote(note.id))
    #expect(plan.sequence(.quote(table.id)) == nil)
    #expect(plan.sequence(.footnote(note.id))?.parent == plan.root)
    let index = try #require(SemanticBlockSequenceIndex.prepare(doc))
    #expect(index.sequence(.footnote(note.id)) != nil)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare(source + "\n", configuration: configuration))
    let foreignNote = try #require(foreign.blocks.last)
    #expect(foreign.revision != plan.revision)
    #expect(plan.sequence(.document(foreign.revision)) == nil)
    #expect(plan.sequence(.footnote(foreignNote.id)) == nil)
    #expect(plan.context.rolePath(for: foreignNote.id) == nil)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}
