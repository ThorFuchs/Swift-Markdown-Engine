// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Admission of an already resolved host value, not proof of its persistence
/// or a grant to read font files, theme libraries, CSS, Typst or resources.
public enum SemanticStylePurpose: String, Sendable, Equatable {
    case saved, working
}

public enum SemanticStyleAdmissionError: Error, Equatable, Sendable {
    case inputBudget
    case malformedTransfer
    case unknownOrNoncanonicalFields
    case invalidIdentity
    case invalidMode
    case invalidProfileInventory
    case invalidRole(SemanticStyleContract.DocumentStyleRole)
    case invalidValue(SemanticStyleContract.DocumentStyleRole, SemanticStyleContract.DocumentStyleProperty)
    case invalidDiagnostics
    case invalidAdjustments
}

extension SemanticStyleContract.ResolvedSemanticStyle {
    /// All explicitly present resolved values. Nil remains contextual
    /// inheritance, not an invitation to resolve another theme or token.
    public var specifiedProperties: Set<SemanticStyleContract.DocumentStyleProperty> {
        var p = text.properties
        if font != nil { p.insert(.font) }
        if foreground != nil { p.insert(.foreground) }
        if size != nil { p.insert(.size) }
        if surface != nil { p.insert(.surface) }
        if marker != nil { p.insert(.markerKind) }
        if layout.leading != nil { p.insert(.leading) }
        if layout.alignment != nil { p.insert(.alignment) }
        if layout.firstLineIndent != nil { p.insert(.firstLineIndent) }
        if layout.before != nil { p.insert(.before) }
        if layout.after != nil { p.insert(.after) }
        if layout.indent != nil { p.insert(.indent) }
        if layout.itemSpacing != nil { p.insert(.itemSpacing) }
        if layout.markerPosition != nil { p.insert(.markerPosition) }
        if layout.measure != nil { p.insert(.measure) }
        return p
    }
}

/// Exact versioned transfer from View Markdown's canonical Encodable
/// ResolvedDocumentTheme. Decode both modes, then validate all resolved
/// fields (synthesized Decodable bypasses the donor's failable initializers).
/// Equality includes the complete typed snapshot, not just a style UUID,
/// revision, mode or a hash. No source-dependent rendering happens here.
public struct SemanticStyleSnapshot: Sendable, Equatable {
    public static let maximumTransferBytes = 256 * 1024
    public let theme: SemanticStyleContract.ResolvedDocumentTheme
    public let purpose: SemanticStylePurpose
    /// SHA-256 of the canonical (sorted-key) JSON of `theme`. The canonical
    /// bytes determine the decoded theme (the round trip is verified at
    /// admission), so equal fingerprints mean equal themes. Views compare
    /// snapshots on every update; this keeps that comparison O(1) instead of
    /// a deep walk of every role (performance review P0-3).
    private let fingerprint: [UInt64]

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.purpose == rhs.purpose && lhs.fingerprint == rhs.fingerprint
    }

    public init(encodedTheme: Data, purpose: SemanticStylePurpose = .saved) throws {
        guard !encodedTheme.isEmpty, encodedTheme.count <= Self.maximumTransferBytes else {
            throw SemanticStyleAdmissionError.inputBudget
        }
        let decoded: SemanticStyleContract.ResolvedDocumentTheme
        let canonical: Data
        do {
            decoded = try JSONDecoder().decode(SemanticStyleContract.ResolvedDocumentTheme.self, from: encodedTheme)
            // A source-owned encoder omits absent optional fields. Detect
            // extra fields and information discarded by ordinary Codable.
            // This is structural value conservation, not a general JSON
            // canonicalization or duplicate-object-key security guarantee.
            let source = try JSONSerialization.jsonObject(with: encodedTheme)
            let roundTrip = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded))
            let before = try JSONSerialization.data(withJSONObject: source, options: [.sortedKeys])
            let after = try JSONSerialization.data(withJSONObject: roundTrip, options: [.sortedKeys])
            guard before == after else {
                throw SemanticStyleAdmissionError.unknownOrNoncanonicalFields
            }
            canonical = after
        } catch let failure as SemanticStyleAdmissionError {
            throw failure
        } catch {
            throw SemanticStyleAdmissionError.malformedTransfer
        }
        try Self.validate(decoded, purpose: purpose)
        self.theme = decoded
        self.purpose = purpose
        let digest = SHA256Digest.hash(Array(canonical))
        self.fingerprint = stride(from: 0, to: 32, by: 8).map { offset in
            digest[offset..<offset + 8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        }
    }

    public func style(for role: SemanticStyleContract.DocumentStyleRole,
                      mode: SemanticStyleContract.ResolvedThemeColorMode)
        -> SemanticStyleContract.ResolvedSemanticStyle? {
        theme.mode(mode).style(for: role)
    }

    public func mode(_ mode: SemanticStyleContract.ResolvedThemeColorMode)
        -> SemanticStyleContract.ResolvedThemeMode {
        theme.mode(mode)
    }

    /// Role inventory is not implementation coverage. This wave does not
    /// claim that any property has yet been projected to SwiftUI.
    public func capability(role: SemanticStyleContract.DocumentStyleRole,
                           property: SemanticStyleContract.DocumentStyleProperty)
        -> NativeSemanticPropertyCapability {
        guard role.nativeProperties.contains(property) else { return .notApplicable }
        guard theme.profile.roles.contains(role) else { return .outsideProfile }
        guard role.isEditableInCurrentProfile else { return .reserved }
        return .pendingProjection
    }
}

public enum NativeSemanticPropertyCapability: String, Sendable, Equatable {
    case notApplicable, outsideProfile, reserved, pendingProjection
}

/// Window-local appearance/adjustment selection stays outside the snapshot.
/// Preserve the donor's 85...135 percent in steps of five and its typed
/// leading/width overrides. Do not convert CSS px to native points here.
public struct SemanticStyleSelection: Sendable, Equatable {
    public let snapshot: SemanticStyleSnapshot
    public let mode: SemanticStyleContract.ResolvedThemeColorMode
    public let adjustments: SemanticStyleContract.ReaderThemeAdjustments

    public init(snapshot: SemanticStyleSnapshot, mode: SemanticStyleContract.ResolvedThemeColorMode,
                adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init()) throws {
        guard (85...135).contains(adjustments.textPercent),
              adjustments.textPercent.isMultiple(of: 5) else {
            throw SemanticStyleAdmissionError.invalidAdjustments
        }
        self.snapshot = snapshot
        self.mode = mode
        self.adjustments = adjustments
    }

    public var resolvedMode: SemanticStyleContract.ResolvedThemeMode { snapshot.mode(mode) }
}

private typealias Contract = SemanticStyleContract
private typealias Role = Contract.DocumentStyleRole
private typealias Property = Contract.DocumentStyleProperty

private extension SemanticStyleSnapshot {
    static func valid(_ color: Contract.ResolvedThemeColor) -> Bool { color.rgb <= 0xFFFFFF }

    static func valid(_ length: Contract.ResolvedLength) -> Bool {
        length.value.isFinite && length.value >= 0 &&
            length.value <= (length.unit == .px ? 2000 : 125)
    }

    static func valid(_ leading: Contract.ResolvedLeading) -> Bool {
        leading.ratio.isFinite && (0.8...3).contains(leading.ratio)
    }

    static func validate(_ theme: Contract.ResolvedDocumentTheme, purpose: SemanticStylePurpose) throws {
        guard theme.identity.revision >= (purpose == .saved ? 1 : 0),
              !theme.identity.name.isEmpty, theme.identity.name.utf8.count <= 1024 else {
            throw SemanticStyleAdmissionError.invalidIdentity
        }
        guard theme.light.mode == .light, theme.dark.mode == .dark else {
            throw SemanticStyleAdmissionError.invalidMode
        }
        guard theme.diagnostics.count <= 256,
              theme.diagnostics.allSatisfy({ $0.detail.utf8.count <= 4096 }) else {
            throw SemanticStyleAdmissionError.invalidDiagnostics
        }
        try validate(theme.light, profile: theme.profile)
        try validate(theme.dark, profile: theme.profile)
    }

    static func validate(_ mode: Contract.ResolvedThemeMode, profile: Contract.ThemeRoleProfile) throws {
        guard [mode.paper, mode.ink, mode.accent, mode.muted, mode.rule, mode.code].allSatisfy({ valid($0) }),
              valid(mode.layout.leading), valid(mode.layout.measure), valid(mode.layout.paragraphSpacing),
              mode.layout.measure.value >= (mode.layout.measure.unit == .px ? 160 : 10),
              mode.layout.paragraphSpacing.value <= (mode.layout.paragraphSpacing.unit == .px ? 512 : 32)
        else { throw SemanticStyleAdmissionError.invalidMode }

        // Check the role array before creating a dictionary: duplicates,
        // omissions and out-of-profile cataloged roles are all refusals.
        guard mode.styles.count == profile.roles.count,
              Set(mode.styles.map(\.role)) == Set(profile.roles) else {
            throw SemanticStyleAdmissionError.invalidProfileInventory
        }
        var index: [Role: Contract.ResolvedSemanticStyle] = [:]
        for style in mode.styles {
            let role = style.role
            guard index.updateValue(style, forKey: role) == nil,
                  style.specifiedProperties.isSubset(of: role.nativeProperties),
                  style.marker.map({ $0.isAllowed(for: role) }) ?? true else {
                throw SemanticStyleAdmissionError.invalidRole(role)
            }
            if !role.isEditableInCurrentProfile {
                guard style == .init(role: role) else { throw SemanticStyleAdmissionError.invalidRole(role) }
                continue
            }
            if let family = style.fontFamily {
                guard style.font != nil, !family.isEmpty, family.count <= 100,
                      !family.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
                      !family.contains("\""), !family.contains("\\") else {
                    throw SemanticStyleAdmissionError.invalidValue(role, .font)
                }
            }
            if let color = style.foreground, !valid(color) {
                throw SemanticStyleAdmissionError.invalidValue(role, .foreground)
            }
            if let size = style.size {
                let bounds: ClosedRange<Double> = size.unit == .px ? 6...128 : 0.375...8
                guard valid(size), bounds.contains(size.value) else {
                    throw SemanticStyleAdmissionError.invalidValue(role, .size)
                }
            }
            if let leading = style.layout.leading, !valid(leading) {
                throw SemanticStyleAdmissionError.invalidValue(role, .leading)
            }
            for (property, length) in [(Property.firstLineIndent, style.layout.firstLineIndent),
                    (.before, style.layout.before), (.after, style.layout.after),
                    (.indent, style.layout.indent), (.itemSpacing, style.layout.itemSpacing)] {
                if let length, !valid(length) || length.value > (length.unit == .px ? 512 : 32) {
                    throw SemanticStyleAdmissionError.invalidValue(role, property)
                }
            }
            if let measure = style.layout.measure {
                guard role == .table, valid(measure),
                      measure.value >= (measure.unit == .px ? 160 : 10) else {
                    throw SemanticStyleAdmissionError.invalidValue(role, .measure)
                }
            }
            switch style.surface {
            case .solid(let fill)?:
                guard valid(fill) else { throw SemanticStyleAdmissionError.invalidValue(role, .surface) }
            case .linearTwoStop(let a, let b, let angle)?:
                guard valid(a), valid(b), angle.isFinite, (-360...360).contains(angle) else {
                    throw SemanticStyleAdmissionError.invalidValue(role, .surface)
                }
            case nil: break
            }
        }

        guard index[.paper]?.foreground == mode.paper,
              let body = index[.body], body.font != nil, body.foreground != nil, body.size != nil,
              body.layout.leading == mode.layout.leading,
              index[.strong]?.text.weight != nil, index[.emphasis]?.text.slant != nil,
              index[.unorderedMarker]?.marker != nil, index[.orderedMarker]?.marker != nil
        else { throw SemanticStyleAdmissionError.invalidMode }

        if profile == .markdownV2 {
            guard let inline = index[.inlineCode], inline.font != nil, inline.size != nil, inline.surface != nil,
                  let rule = index[.thematicBreak], rule.foreground != nil,
                  rule.layout.before != nil, rule.layout.after != nil,
                  let checked = index[.checkedMarker], checked.foreground != nil,
                  checked.size != nil, checked.surface != nil,
                  let unchecked = index[.uncheckedMarker], unchecked.foreground != nil,
                  unchecked.size != nil, unchecked.surface != nil else {
                throw SemanticStyleAdmissionError.invalidMode
            }
        }
    }
}
