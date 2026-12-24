// SPDX-License-Identifier: Apache-2.0
import DocumentStyles

/// What the native renderer knows about the shared roles of DocumentStyles:
/// which profile a role belongs to, whether the renderer projects it, and
/// which of its properties the native style snapshot admits. The roles
/// themselves, their IDs and their names are defined in DocumentStyles only.
extension DocumentStyleRole {
    public static let v1Roles: [Self] = [
        .paper, .body, .h1, .h2, .h3, .h4, .h5, .h6, .link, .quote,
        .code, .tableHeader, .paragraph, .strong, .emphasis,
        .unorderedList, .orderedList, .listItem, .unorderedMarker, .orderedMarker,
    ]
    public static let v2CoreAdditions: [Self] = [
        .strikethrough, .inlineCode, .thematicBreak, .taskListItem,
        .checkedMarker, .uncheckedMarker, .table, .tableHeaderRow,
        .tableBodyRow, .tableBodyCell, .image,
    ]
    public static let richContentAdditions: [Self] = [
        .inlineMath, .displayMath, .diagram, .rendererDiagnostic, .unsupportedContent,
    ]
    public static let optionalAdditions: [Self] = [.footnote, .footnoteReference]

    /// Every role this package has a place for. DocumentStyles has more, such
    /// as the alerts and the figure caption; the native renderer doesn't
    /// style those yet.
    public static let nativeCatalog: [Self] =
        v1Roles + v2CoreAdditions + richContentAdditions + optionalAdditions

    /// The tier of the role. A role outside ``nativeCatalog`` is optional.
    public var coverageTier: SemanticStyleContract.SemanticCoverageTier {
        if Self.v1Roles.contains(self) { return .existing }
        if Self.v2CoreAdditions.contains(self) { return .coreExtension }
        if Self.richContentAdditions.contains(self) { return .richContent }
        return .optional
    }

    public static let f3b1Activated: [Self] = [.strikethrough, .inlineCode, .thematicBreak]
    public static let f3b2WebKitActivated: [Self] = [.taskListItem, .checkedMarker, .uncheckedMarker]
    public static let tableRoles: [Self] = [.table, .tableHeaderRow, .tableBodyRow, .tableHeader, .tableBodyCell]

    /// Candidate activation, independent of the saved profile's role set.
    /// Callers must also check profile membership before editing or emission.
    public var isEditableInCurrentProfile: Bool {
        coverageTier == .existing || Self.f3b1Activated.contains(self) ||
            Self.f3b2WebKitActivated.contains(self) || Self.tableRoles.contains(self)
    }

    /// Whether the role came with version 3 of the theme format.
    public var introducedInStudioV3: Bool { formatVersion == 3 }

    /// The properties the native style snapshot admits for the role: those a
    /// theme may set (`properties`), except where the native renderer differs.
    /// Every difference is listed in ``propertiesWithoutNativeProjection`` or
    /// ``propertiesAdmittedNativelyOnly``.
    public var nativeProperties: Set<DocumentStyleProperty> {
        properties.intersection(Self.nativelyCarriedProperties)
            .subtracting(propertiesWithoutNativeProjection)
            .union(propertiesAdmittedNativelyOnly)
    }

    /// The properties the resolved wire model has a field for. A property that
    /// DocumentStyles adds later stays out until the model carries it.
    static let nativelyCarriedProperties: Set<DocumentStyleProperty> = [
        .font, .foreground, .size, .surface, .weight, .slant, .decoration,
        .leading, .measure, .alignment, .firstLineIndent, .before, .after,
        .indent, .itemSpacing, .markerPosition, .markerKind,
    ]

    /// Properties a theme may set for the role that don't reach the native
    /// text renderer. Math and diagram artwork reads them from the resolved
    /// theme through `RichContentStyle` instead.
    public var propertiesWithoutNativeProjection: Set<DocumentStyleProperty> {
        switch self {
        // The renderer draws the line of struck text itself.
        case .strikethrough: [.decoration]
        // The color of a table's rules.
        case .table: [.foreground]
        // Cells align by their Markdown column.
        case .tableBodyCell: [.alignment]
        case .inlineMath, .displayMath: [.font]
        case .diagram: [.font, .foreground, .size, .palette]
        default: []
        }
    }

    /// Properties the snapshot admits although a DocumentStyles theme can't
    /// set them. Transfers written before DocumentStyles became the style
    /// authority may hold them.
    public var propertiesAdmittedNativelyOnly: Set<DocumentStyleProperty> {
        switch self {
        case .strikethrough: [.font, .size, .weight, .slant]
        case .inlineCode: [.slant]
        case .table: [.measure]
        case .tableHeaderRow, .tableBodyRow: [.foreground]
        case .footnote: [.weight, .slant, .surface]
        case .footnoteReference: [.font, .slant]
        case .rendererDiagnostic, .unsupportedContent: [.weight, .slant, .leading, .before, .after]
        default: []
        }
    }
}
