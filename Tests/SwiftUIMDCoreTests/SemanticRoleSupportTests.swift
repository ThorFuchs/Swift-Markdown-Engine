// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import SwiftUIMDCore
import Testing

private typealias Contract = SemanticStyleContract

/// One role list: the names the engine uses are the types of DocumentStyles,
/// so a second list can't come back without failing to compile here.
@Test func roleVocabularyIsTheOneOfDocumentStyles() {
    let role: DocumentStyles.DocumentStyleRole = Contract.DocumentStyleRole.body
    let property: DocumentStyles.DocumentStyleProperty = Contract.DocumentStyleProperty.font
    let weight: DocumentStyles.StyleFontWeight = Contract.StyleFontWeight.bold
    let slant: DocumentStyles.StyleFontSlant = Contract.StyleFontSlant.italic
    let alignment: DocumentStyles.StyleAlignment = Contract.StyleAlignment.center
    let position: DocumentStyles.StyleMarkerPosition = Contract.StyleMarkerPosition.inside
    let marker: DocumentStyles.StyleMarkerKind = Contract.StyleMarkerKind.disc
    #expect(role == .body && property == .font && weight == .bold && slant == .italic)
    #expect(alignment == .center && position == .inside && marker == .disc)
}

@Test func nativeCatalogKeepsItsRolesAndNamesTheRest() {
    typealias Role = DocumentStyleRole
    #expect(Role.v1Roles.count == 20)
    #expect(Role.v2CoreAdditions.count == 11)
    #expect(Role.nativeCatalog.count == 38)
    #expect(Set(Role.nativeCatalog).count == 38)
    // Roles DocumentStyles 0.1 has and the native renderer doesn't style.
    // A newer Swift-Style-Engine may add more; these stay named.
    let missing = Set(Role.allCases).subtracting(Role.nativeCatalog)
    #expect(missing.isSuperset(of: [
        .figureCaption, .alertNote, .alertTip, .alertImportant, .alertWarning, .alertCaution,
    ]))
    for role in missing { #expect(!role.isEditableInCurrentProfile, "\(role.rawValue)") }
}

/// The properties the snapshot admitted before the vocabulary was shared,
/// written out. A change here changes which transfers the engine accepts.
@Test func nativePropertiesKeepTheAdmissionOfTheWireContract() {
    typealias Role = DocumentStyleRole
    let text: Set<DocumentStyleProperty> = [.font, .foreground, .size, .weight, .slant]
    let block: Set<DocumentStyleProperty> = [.before, .after, .leading]
    var expected: [Role: Set<DocumentStyleProperty>] = [
        .paper: [.foreground],
        .body: text.union([.leading, .measure]),
        .link: text.union([.decoration]),
        .strong: text.union([.decoration]),
        .emphasis: text.union([.decoration]),
        .quote: text.union(block).union([.surface]),
        .code: text.union([.surface]),
        .tableHeader: text.union([.surface]),
        .paragraph: text.union(block).union([.alignment, .firstLineIndent]),
        .listItem: text.union([.alignment, .leading, .itemSpacing]),
        .strikethrough: text,
        .inlineCode: text.union([.surface]),
        .thematicBreak: [.foreground, .before, .after],
        .taskListItem: text.union([.alignment, .leading, .itemSpacing]),
        .checkedMarker: [.foreground, .size, .surface],
        .uncheckedMarker: [.foreground, .size, .surface],
        .table: [.measure, .before, .after, .surface],
        .tableHeaderRow: [.foreground, .surface],
        .tableBodyRow: [.foreground, .surface],
        .tableBodyCell: text.union([.surface]),
        .image: [.measure, .alignment, .before, .after, .surface],
        .diagram: [.measure, .alignment, .before, .after, .surface],
        .inlineMath: [.size, .foreground],
        .displayMath: [.size, .foreground, .alignment, .before, .after, .surface],
        .rendererDiagnostic: text.union(block).union([.surface]),
        .unsupportedContent: text.union(block).union([.surface]),
        .footnote: text.union(block).union([.surface]),
        .footnoteReference: text,
    ]
    for role in [Role.h1, .h2, .h3, .h4, .h5, .h6] { expected[role] = text.union(block) }
    for role in [Role.unorderedList, .orderedList] { expected[role] = [.indent, .before, .after, .markerPosition] }
    for role in [Role.unorderedMarker, .orderedMarker] {
        expected[role] = [.font, .foreground, .size, .weight, .markerKind]
    }
    #expect(Set(expected.keys) == Set(Role.nativeCatalog))
    for role in Role.nativeCatalog { #expect(role.nativeProperties == expected[role], "\(role.rawValue)") }
}

/// The two lists of differences hold real differences only: an entry that
/// DocumentStyles has caught up with must go.
@Test func nativeDifferencesFromDocumentStylesAreExact() {
    for role in DocumentStyleRole.allCases {
        #expect(role.propertiesWithoutNativeProjection.isSubset(of: role.properties), "\(role.rawValue)")
        #expect(role.propertiesAdmittedNativelyOnly.isDisjoint(with: role.properties), "\(role.rawValue)")
    }
}
