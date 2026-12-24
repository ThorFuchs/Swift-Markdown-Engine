// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD

/// The look of a Word document: its styles, and what the writer sets where a style can't.
///
/// The styles come from the caller, for example from `DOCXThemeProjector` in Swift-Styles, and need the IDs that its
/// `Docs/OfficeElements.md` lists. The markup is written as it is, so it must be well-formed.
public struct DOCXTheme: Sendable, Hashable {
    /// What a level of a list says beside its number and its indent.
    public struct Marker: Sendable, Hashable {
        /// The value of `w:numFmt`, such as `bullet` or `decimal`.
        public var format: String
        /// The bullet, or `%1` for the number. The writer puts the period or parenthesis after a number.
        public var text: String
        /// The value of `w:suff`: `tab`, `space` or `nothing`.
        public var suffix: String
        /// The value of `w:lvlJc`: `left`, `center` or `right`.
        public var justification: String
        /// The element `w:rPr`, or empty.
        public var runProperties: String

        public init(format: String, text: String, suffix: String, justification: String, runProperties: String = "") {
            self.format = format
            self.text = text
            self.suffix = suffix
            self.justification = justification
            self.runProperties = runProperties
        }

        var isValid: Bool {
            format.wholeMatch(of: /[A-Za-z]+/) != nil && ["tab", "space", "nothing"].contains(suffix)
                && ["left", "center", "right"].contains(justification)
        }
    }

    /// The part `word/styles.xml`.
    public var styles: String
    /// The element `w:background`, or empty. ``DOCXPages/background`` replaces it.
    public var background: String
    /// Elements that come first in `w:settings`, or empty. ``DOCXPages/settings`` replaces them.
    public var settings: String
    public var bullet: Marker
    public var number: Marker
    /// Elements for `w:rPr` beside a character style, by its ID.
    public var directProperties: [String: String]
    /// Elements for `w:rPr` in the runs of equations: `InlineMath` and `DisplayMath`.
    public var mathProperties: [String: String]
    /// The value of `m:jc` for display equations: `left`, `center` or `right`.
    public var mathAlignment: String
    public var layout: WordProcessorLayout

    public init(
        styles: String, background: String = "", settings: String = "", bullet: Marker, number: Marker,
        directProperties: [String: String] = [:], mathProperties: [String: String] = [:],
        mathAlignment: String = "center", layout: WordProcessorLayout
    ) {
        self.styles = styles
        self.background = background
        self.settings = settings
        self.bullet = bullet
        self.number = number
        self.directProperties = directProperties
        self.mathProperties = mathProperties
        self.mathAlignment = mathAlignment
        self.layout = layout
    }

    var isValid: Bool {
        bullet.isValid && number.isValid && layout.isValid && ["left", "center", "right"].contains(mathAlignment)
    }
}
