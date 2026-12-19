# Export helpers

`SwiftMDExport` holds format-independent steps around the writers.

| API | Platforms | Purpose |
| --- | --- | --- |
| `ExportPageSelection` | All | Parses and checks a one-based page selection such as `1-3,5` |
| `ExportBitmapDimensions` | All | Computes the pixel size of a page at a resolution |
| `GeneratedArchiveInventory` | All | Lists the entries of a ZIP, Web Archive, MHTML or WARC file that Swift-MD wrote, as a check before saving |
| `PDFOutputWriter` | macOS | Keeps selected pages of a PDF, optionally with smaller images |
| `QuartzPDFOutput` | macOS | Applies a Quartz filter from the system to a PDF |
| `PDFPageRasterizer` | Apple platforms | Renders selected PDF pages as PNG or JPEG |

The PDF helpers have page and pixel limits and check for cancellation between
pages. They do not certify links, outlines, tags or PDF/A conformance.
