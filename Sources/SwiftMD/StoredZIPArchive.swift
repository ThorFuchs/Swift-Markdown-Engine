// SPDX-License-Identifier: Apache-2.0
import ZIPFormat

/// The deterministic ZIP writer for generated packages such as EPUB, DOCX, ODT
/// and page-image archives, from Swift-ZIP.
///
/// Entries are stored without compression, in the given order, with fixed
/// timestamps, so equal input always gives equal bytes.
package typealias StoredZIPArchive = ZIPFormat.StoredZIPArchive
