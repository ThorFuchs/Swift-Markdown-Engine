// SPDX-License-Identifier: Apache-2.0
import CoreText
import Foundation
import SwiftUI

/// Performance review P0-2: process-wide memo of the font facts that native
/// preparation used to measure again for every paragraph, heading and list
/// marker (the installed family list and hosting-view probes).
///
/// Every entry is a pure function of its key for the lifetime of the font
/// environment, so a hit returns exactly what a new measurement would. The
/// whole memo is dropped when the registered fonts change.
@MainActor
enum NativeSemanticMetricsCache {
    private static var families: Set<String>?
    private static let intervals = Table<Font>()
    private static let zeros = Table<Font>()
    private static let markers = Table<MarkerKey>()
    private static var observer: (any NSObjectProtocol)?
    /// Bounds for hosts that cycle through many sizes or themes.
    static let maximumEntries = 512

    struct MarkerKey: Hashable {
        let label: String
        let font: Font
        let glyphSize: Double?
    }

    /// One memo table. Only successful measurements are kept; a refusal is
    /// measured again. The measurement runs outside any access to the table.
    @MainActor final class Table<Key: Hashable> {
        private var values: [Key: Double] = [:]

        func value(for key: Key, _ measure: () -> Double?) -> Double? {
            observeFontChanges()
            if let value = values[key] { return value }
            guard let value = measure() else { return nil }
            if values.count >= NativeSemanticMetricsCache.maximumEntries { values.removeAll(keepingCapacity: true) }
            values[key] = value
            return value
        }

        func removeAll() { values.removeAll() }
    }

    static func installedFamilies(_ make: () -> Set<String>) -> Set<String> {
        observeFontChanges()
        if let families { return families }
        let value = make()
        families = value
        return value
    }

    static func naturalInterval(_ font: Font, _ measure: () -> Double?) -> Double? {
        intervals.value(for: font, measure)
    }

    static func intrinsicZero(_ font: Font, _ measure: () -> Double?) -> Double? {
        zeros.value(for: font, measure)
    }

    static func markerWidth(_ key: MarkerKey, _ measure: () -> Double?) -> Double? {
        markers.value(for: key, measure)
    }

    static func removeAll() {
        families = nil
        intervals.removeAll()
        zeros.removeAll()
        markers.removeAll()
    }

    private static func observeFontChanges() {
        guard observer == nil else { return }
        let name = Notification.Name(kCTFontManagerRegisteredFontsChangedNotification as String)
        observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NativeSemanticMetricsCache.removeAll() }
        }
    }
}
