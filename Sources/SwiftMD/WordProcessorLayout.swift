// SPDX-License-Identifier: Apache-2.0

/// What the styles of a Word document or an OpenDocument text can't say, because it depends on the neighbors of a
/// paragraph or belongs to a picture. All lengths are in points.
///
/// `SwiftMDDOCX.DOCXTheme` and `SwiftMDODT.ODTTheme` use it. The values come from the caller, for example from a theme
/// in Swift-Styles.
public struct WordProcessorLayout: Sendable, Hashable {
    /// A bulleted or numbered list.
    public struct List: Sendable, Hashable {
        /// How far the text of a level stands to the right of the level around it.
        public var indent: Double
        /// The gap between the marker and the text, or 0 if the marker stands in the first line.
        public var hanging: Double
        /// The space around an outer list.
        public var before: Double
        public var after: Double
        /// The space around a list inside a list.
        public var innerBefore: Double
        public var innerAfter: Double

        public init(
            indent: Double, hanging: Double, before: Double, after: Double, innerBefore: Double, innerAfter: Double
        ) {
            self.indent = indent
            self.hanging = hanging
            self.before = before
            self.after = after
            self.innerBefore = innerBefore
            self.innerAfter = innerAfter
        }
    }

    /// The box of a style.
    public struct Box: Sendable, Hashable {
        /// The space around it, as in the style.
        public var before: Double
        public var after: Double
        /// The room between its left edge and the text.
        public var indent: Double

        public init(before: Double, after: Double, indent: Double) {
            self.before = before
            self.after = after
            self.indent = indent
        }
    }

    /// The space between two paragraphs of the same quote, alert, list item or footnote.
    public var paragraphGap: Double
    /// The boxes of quotes, alerts, code and figures, by style.
    public var boxes: [String: Box]
    public var unorderedList: List
    public var orderedList: List
    /// The space between list items, and above a task.
    public var itemSpacing: Double
    public var taskItemSpacing: Double
    /// The space around a table.
    public var tableBefore: Double
    public var tableAfter: Double
    /// The space on both sides of a cell's text together.
    public var cellPadding: Double
    /// The largest width of a picture, by the style of its paragraph.
    public var figureWidths: [String: Double]

    public init(
        paragraphGap: Double, boxes: [String: Box], unorderedList: List, orderedList: List, itemSpacing: Double,
        taskItemSpacing: Double, tableBefore: Double, tableAfter: Double, cellPadding: Double,
        figureWidths: [String: Double]
    ) {
        self.paragraphGap = paragraphGap
        self.boxes = boxes
        self.unorderedList = unorderedList
        self.orderedList = orderedList
        self.itemSpacing = itemSpacing
        self.taskItemSpacing = taskItemSpacing
        self.tableBefore = tableBefore
        self.tableAfter = tableAfter
        self.cellPadding = cellPadding
        self.figureWidths = figureWidths
    }

    /// Whether a word processor can show every length.
    package var isValid: Bool {
        let lists = [unorderedList, orderedList].flatMap {
            [$0.indent, $0.hanging, $0.before, $0.after, $0.innerBefore, $0.innerAfter]
        }
        let lengths =
            [paragraphGap, itemSpacing, taskItemSpacing, tableBefore, tableAfter, cellPadding] + lists
            + boxes.values.flatMap { [$0.before, $0.after, $0.indent] }
        return lengths.allSatisfy { (0...1500).contains($0) }
            && figureWidths.values.allSatisfy { $0.isFinite && $0 >= 1 }
    }

    /// The space around a block that stands among others: `nil` is the style's own.
    package struct Edges: Sendable, Hashable {
        package var before: Double?
        package var after: Double?

        package init(before: Double? = nil, after: Double? = nil) {
            self.before = before
            self.after = after
        }
    }

    /// The space around the block at an index of a box or list item.
    ///
    /// The first and the last block keep the space of the whole. Between two blocks stands the paragraph gap, or none
    /// where a list follows the words of a tight item.
    package func edges(of index: Int, in blocks: [SemanticBlock], whole: Edges, isTight: Bool) -> Edges {
        var result = Edges(before: index == 0 ? whole.before : 0, after: whole.after)
        if index + 1 < blocks.count {
            if isTight, case .list = blocks[index + 1].content { result.after = 0 } else { result.after = paragraphGap }
        }
        return result
    }

    /// What a list stands in.
    package enum ListPlace: Sendable, Hashable {
        case text, box, item
    }

    /// The space around an item of a list with `count` items. `whole` is the space around the list among its neighbors.
    package func edges(
        ofItem index: Int, count: Int, isTask: Bool, isTight: Bool, list: List, in place: ListPlace, whole: Edges
    ) -> Edges {
        let spacing = isTask ? taskItemSpacing : itemSpacing
        var result = Edges(before: isTight ? spacing : max(spacing, paragraphGap), after: 0)
        switch place {
        case .text:
            if index == 0 { result.before = list.before }
            if index == count - 1 { result.after = list.after }
        case .box:
            // At the edge of a box stands the box's own space.
            if index == 0 { result.before = whole.before == nil ? nil : list.before }
            if index == count - 1 { result.after = whole.after == nil ? nil : list.after }
        case .item:
            if index == 0 { result.before = list.innerBefore }
            if index == count - 1 { result.after = max(whole.after ?? 0, list.innerAfter) }
        }
        return result
    }
}
