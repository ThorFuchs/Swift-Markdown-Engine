// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

extension MarkdownAlert.Kind {
    /// The English title GitHub shows above an alert, such as "Note".
    public var title: String {
        switch self {
        case .note: "Note"
        case .tip: "Tip"
        case .important: "Important"
        case .warning: "Warning"
        case .caution: "Caution"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
}
