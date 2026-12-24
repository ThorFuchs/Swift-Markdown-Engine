// SPDX-License-Identifier: Apache-2.0
import SwiftMD

/// The look of an OpenDocument text: its styles, and what the writer sets where a style can't.
///
/// The styles come from the caller, for example from `ODTThemeProjector` in Swift-Styles, and need the names that its
/// `Docs/OfficeElements.md` lists. The markup is written as it is, so it must be well-formed.
public struct ODTTheme: Sendable, Hashable {
    /// Elements for `office:styles`.
    public var styles: String
    /// The styles `Table`, `HeaderCell` and `BodyCell`, for the automatic styles of `content.xml`.
    public var tableStyles: String
    /// Elements for the configuration settings in `settings.xml`, or empty.
    public var settings: String
    /// Attributes for `style:page-layout-properties`, or empty. ``ODTPages`` replaces them.
    public var pageProperties: String
    /// Attributes for a MathML `mstyle` element around the content of a formula: `InlineMath` and `DisplayMath`.
    public var mathProperties: [String: String]
    public var layout: WordProcessorLayout

    public init(
        styles: String, tableStyles: String, settings: String = "", pageProperties: String = "",
        mathProperties: [String: String] = [:], layout: WordProcessorLayout
    ) {
        self.styles = styles
        self.tableStyles = tableStyles
        self.settings = settings
        self.pageProperties = pageProperties
        self.mathProperties = mathProperties
        self.layout = layout
    }
}
