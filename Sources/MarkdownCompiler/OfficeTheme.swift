// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import SwiftMD
import SwiftMDDOCX
import SwiftMDODT

extension DOCXTheme {
    /// The parts that Swift-Styles writes for a theme.
    public init(_ parts: DOCXThemeParts) {
        self.init(
            styles: parts.styles, background: parts.background, settings: parts.settings,
            bullet: Marker(parts.unorderedList), number: Marker(parts.orderedList),
            directProperties: parts.directProperties, mathProperties: parts.mathProperties,
            mathAlignment: parts.mathAlignment, layout: WordProcessorLayout(parts.layout))
    }
}

extension DOCXTheme.Marker {
    fileprivate init(_ list: DOCXThemeParts.List) {
        self.init(
            format: list.format, text: list.text, suffix: list.suffix, justification: list.justification,
            runProperties: list.runProperties)
    }
}

extension ODTTheme {
    /// The parts that Swift-Styles writes for a theme.
    public init(_ parts: ODTThemeParts) {
        self.init(
            styles: parts.styles, tableStyles: parts.tableStyles, settings: parts.settings,
            pageProperties: parts.pageProperties, mathProperties: parts.mathProperties,
            layout: WordProcessorLayout(parts.layout))
    }
}

extension WordProcessorLayout {
    fileprivate init(_ layout: OfficeThemeLayout) {
        self.init(
            paragraphGap: layout.paragraphGap,
            boxes: layout.boxes.mapValues { Box(before: $0.before, after: $0.after, indent: $0.indent) },
            unorderedList: List(layout.unorderedList), orderedList: List(layout.orderedList),
            itemSpacing: layout.itemSpacing, taskItemSpacing: layout.taskItemSpacing, tableBefore: layout.tableBefore,
            tableAfter: layout.tableAfter, cellPadding: layout.cellPadding, figureWidths: layout.figureWidths)
    }
}

extension WordProcessorLayout.List {
    fileprivate init(_ list: OfficeThemeLayout.List) {
        self.init(
            indent: list.indent, hanging: list.hanging, before: list.before, after: list.after,
            innerBefore: list.innerBefore, innerAfter: list.innerAfter)
    }
}
