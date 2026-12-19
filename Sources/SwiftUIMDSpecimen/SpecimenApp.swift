// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import SwiftGFM
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore

@main @MainActor
struct SwiftUIMDSpecimenApp: App {
    private let attachment = Result { try AttachmentSpecimen() }

    var body: some Scene {
        WindowGroup("SwiftUI-MD · Document Specimen") {
            SpecimenView(attachment: attachment)
        }
        .defaultSize(width: 820, height: 740)
    }
}

@MainActor
private struct Specimen {
    static let source = """
    # A native reading surface

    The **document** is the primary abstraction, not the *editor*. A **strong and *emphasized*** sequence and ~~obsolete text~~ belong to one native paragraph.

    ## Prepare once, render anywhere

    Inline code such as `let document = prepare(source)` is literal. Escaped stars: \\*literal\\*. An [inert reference][docs] does not open a URL.

    A soft
    line break wraps naturally. A hard break follows here.\\
    This begins a new line. Unicode: café, é, λ, Ελληνικά, العربية, 👩‍💻.

    ```swift
    let document = try MarkdownPreparer().prepare(source)
    let view = MarkdownView(markdown: source)
    ```

    ---

    ### Semantic block views

    The document has explicit sibling spacing. Style changes reuse the semantic preparation; resizing only reflows the native views.

    #### Heading level four

    ##### Heading level five

    ###### Heading level six

    An image request remains visible: ![sample diagram](/diagram.png). Raw inline markup stays inert: <b>not HTML</b>.

    > **A native quotation** preserves the complete child sequence.
    >
    > > Nested quotation with *emphasis* and `inline code`.

    ## Lists and tasks

    8. First item
       - A nested bullet
       - [x] Native text
       - [ ] Attachment rendering
    9. Another item with a long description that wraps in the reading column.
    10. Final item

    ## Native table

    | Component | Status | Count |
    | :--- | :---: | ---: |
    | Parser | **Ready** | 27 |
    | Native text | *Ready* | 21 |
    | Grid | `Native` | 3 |
    | Empty cell | | 0 |

    A wide table can be scrolled horizontally when necessary.

    [docs]: https://example.org/manual
    """

    /// NR09C owner review: links, accessibility semantics, endnote
    /// navigation and localization in one document.
    static let review = """
    # Accessibility review

    Links: an admitted [secure guide](https://example.org/guide "Guide"), a refused [mail link](mailto:someone@example.org) and an invalid [broken link](<a b>). The renderer never opens any of them itself.

    ## Semantics

    - [x] A finished task
    - [ ] An open task
    - A plain item

    1. First numbered item
    2. Second numbered item

    3) A list that starts at three
    4) Its second item

    | Feature | Spoken as |
    | :--- | :--- |
    | Heading | header with level |
    | Table | summary with rows and columns |

    $$
    E = mc^2
    $$

    Inline formula $a^2 + b^2$ and an image without a catalog: ![diagram](/diagram.png).

    ---

    ## Endnotes

    The first claim[^one] and a second claim[^two] each have a note. The first note is cited again[^one].

    > A quoted citation[^two] inside a quote.

    [^one]: The first note, referenced twice.

    [^two]: The second note, referenced twice.
    """

    static let largeSource = (0..<1500).map { i in
        "## Section \(i)\n\nA **prepared** paragraph with `code` and a [reference][ref].\n\n"
    }.joined() + "[ref]: /manual\n"
}

/// NR09C host for the owner review: admits https links only, reports
/// activations instead of opening them and performs endnote navigation
/// through the surrounding ScrollViewReader.
@Observable @MainActor
private final class ReviewHost: NativeLinkAuthority, NativeDocumentNavigator {
    var lastEvent = "No activation yet"
    var pending: NativeSemanticAnchor?

    func admits(_ link: SemanticLinkOccurrence) -> Bool { link.url?.scheme == "https" }
    func activate(_ link: SemanticLinkOccurrence) { lastEvent = "Activated \(link.destination)" }
    func reveal(_ request: NativeSemanticNavigationRequest) {
        switch request {
        case .endnote(let number, _): lastEvent = "Jump to footnote \(number)"
        case .reference(let number, let ordinal, _):
            lastEvent = "Back to reference \(ordinal) of footnote \(number)"
        }
        pending = request.anchor
    }
}

private struct SpecimenView: View {
    let attachment: Result<AttachmentSpecimen, Error>
    @State private var width: Double = 560
    @State private var editorial = true
    @State private var large = false
    @State private var showAttachments = true
    @State private var review = false
    @State private var language = "system"
    @State private var host = ReviewHost()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Document Specimen").font(.headline)
                    Text("NR06 · Baseline-aware native attachments").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Review", isOn: $review)
                    .toggleStyle(.switch)
                Picker("Language", selection: $language) {
                    Text("System").tag("system")
                    Text("English").tag("en")
                    Text("Deutsch").tag("de")
                }
                .frame(width: 150)
                .disabled(!review)
                Toggle("Attachments", isOn: $showAttachments)
                    .toggleStyle(.switch)
                    .disabled(review)
                Toggle("Large", isOn: $large)
                    .toggleStyle(.switch)
                    .disabled(showAttachments)
                Picker("Style", selection: $editorial) {
                    Text("Editorial").tag(true)
                    Text("System").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
                Slider(value: $width, in: 180...600)
                    .frame(width: 130)
                Text("\(Int(width)) pt").font(.caption.monospacedDigit())
                    .frame(width: 48, alignment: .trailing)
            }
            .padding(16)
            Divider()
            if review {
                Text(verbatim: host.lastEvent)
                    .font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            ScrollViewReader { proxy in
            ScrollView {
                Group {
                    if review {
                        MarkdownView(markdown: Specimen.review,
                                     configuration: MarkdownConfiguration(extensions: .gfm, options: [.footnotes]),
                                     mathRecognition: .enabled,
                                     links: host, navigator: host)
                            .environment(\.locale, language == "system" ? Locale.current : Locale(identifier: language))
                    } else if showAttachments {
                        switch attachment {
                        case .success(let value):
                            VStack(alignment: .leading, spacing: 18) {
                                Text("Inline attachment laboratory")
                                    .font(.title2.weight(.semibold))
                                Text("One native Text layout. Prepared artwork at its resolved baseline.")
                                    .font(.caption).foregroundStyle(.secondary)
                                MarkdownInlineView(content: editorial ? value.editorial : value.system)
                                    .fixedSize(horizontal: false, vertical: true)
                                Divider()
                                Text("The symbols are synthetic native drawings, not rendered math or loaded images. Resize to observe reflow.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        case .failure(let error):
                            Text(verbatim: String(describing: error))
                        }
                    } else {
                        // NR09B.7c.3: canonical default semantic style.
                        MarkdownView(markdown: large ? Specimen.largeSource : Specimen.source,
                                     layout: large ? .lazy : .eager)
                    }
                }
                    .frame(width: width, alignment: .leading)
                    .padding(30)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .padding(20)
            }
            .background(.quaternary.opacity(0.35))
            .onChange(of: host.pending) { _, anchor in
                guard let anchor else { return }
                withAnimation { proxy.scrollTo(anchor, anchor: .top) }
                host.pending = nil
            }
            }
        }
        .frame(minWidth: 930, minHeight: 460)
    }
}
@MainActor
private struct AttachmentSpecimen {
    enum Failure: Error { case invalidFixture }

    let editorial: NativeInlineText
    let system: NativeInlineText

    init() throws {
        let source = "The **native** reading surface embeds ![badge](/synthetic) a small drawing, then ![tall](/synthetic) a taller drawing with descent. The same artwork ![badge](/synthetic) can occur again, while the text wraps naturally."
        let document = try MarkdownPreparer().prepare(source)
        guard let block = document.blocks.first, case .paragraph(let runs) = block.content else {
            throw Failure.invalidFixture
        }
        let projection = InlineTextProjection(runs, configuration: document.configuration)
        let ids = projection.runs.filter { $0.role == .imageFallback }.map(\.id)
        guard ids.count == 3,
              let badgeMetrics = InlineAttachmentMetrics(width: 48, ascent: 18, descent: 5),
              let tallMetrics = InlineAttachmentMetrics(width: 38, ascent: 26, descent: 11) else {
            throw Failure.invalidFixture
        }
        let badge = Image(size: CGSize(width: 48, height: 23)) { context in
            context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 48, height: 23), cornerRadius: 5),
                         with: .color(Color(red: 0.08, green: 0.46, blue: 0.43)))
            var mark = Path()
            mark.move(to: CGPoint(x: 13, y: 12))
            mark.addLine(to: CGPoint(x: 20, y: 17))
            mark.addLine(to: CGPoint(x: 35, y: 6))
            context.stroke(mark, with: .color(.white), lineWidth: 2.5)
        }
        let tall = Image(size: CGSize(width: 38, height: 37)) { context in
            let ink = Color(red: 0.2, green: 0.38, blue: 0.65)
            context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 38, height: 37), cornerRadius: 5),
                         with: .color(ink.opacity(0.15)))
            context.fill(Path(ellipseIn: CGRect(x: 12, y: 4, width: 14, height: 14)), with: .color(ink))
            context.fill(Path(CGRect(x: 4, y: 25, width: 30, height: 2)), with: .color(ink))
            context.fill(Path(ellipseIn: CGRect(x: 16, y: 28, width: 6, height: 6)), with: .color(ink))
        }
        guard let a = NativeInlineAttachment(metrics: badgeMetrics, artwork: badge, accessibilityLabel: "checkmark badge"),
              let b = NativeInlineAttachment(metrics: tallMetrics, artwork: tall, accessibilityLabel: "tall geometric symbol") else {
            throw Failure.invalidFixture
        }
        let bindings = [ids[0]: a, ids[1]: b, ids[2]: a]
        editorial = try NativeInlineTextRenderer.prepare(
            projection, style: .init(font: .system(size: 21, design: .serif)), attachments: bindings)
        system = try NativeInlineTextRenderer.prepare(
            projection, style: .init(font: .system(size: 19)), attachments: bindings)
    }
}
#else
/// The specimen window is macOS-only; on other platforms the executable
/// still links (so the package's test schemes build) and says so.
@main
enum SwiftUIMDSpecimenUnavailable {
    static func main() {
        print("SwiftUIMDSpecimen is a macOS specimen window.")
    }
}
#endif
