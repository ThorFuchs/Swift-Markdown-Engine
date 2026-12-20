// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics

/// Admits images that sit beside a document on disk, for hosts such as the
/// command line that publish a file. The engine itself never reads files.
///
/// Only relative destinations are read, percent-decoded and resolved
/// against `directory`; a path that leaves the directory (`..`, a symbolic
/// link elsewhere), an absolute path or any URL with a scheme is skipped,
/// and nothing is fetched. Skipped images stay missing, so writers keep the
/// alternative text and strict publication refuses.
public enum LocalMedia {
    /// Media types by lowercased file extension.
    public static let formats = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "svg": "image/svg+xml"]

    /// A catalog with the snapshot's local images found under `directory`.
    public static func catalog(for snapshot: DocumentSnapshot, in directory: URL) -> MediaCatalog {
        let base = directory.standardizedFileURL.resolvingSymlinksInPath()
        var items: [String: MediaCatalog.Item] = [:]
        for occurrence in snapshot.occurrences where occurrence.kind == .image {
            let destination = occurrence.payload
            guard items[destination] == nil, !destination.isEmpty, !destination.hasPrefix("/"),
                !destination.contains(":"), let decoded = destination.removingPercentEncoding,
                let format = formats[(decoded as NSString).pathExtension.lowercased()]
            else { continue }
            let file = base.appendingPathComponent(decoded).standardizedFileURL.resolvingSymlinksInPath()
            guard file.path.hasPrefix(base.path + "/"), let data = try? Data(contentsOf: file) else { continue }
            items[destination] = MediaCatalog.Item(data: Array(data), format: format)
        }
        return MediaCatalog(items)
    }
}
