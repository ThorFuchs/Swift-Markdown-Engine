// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
@_exported import MarkdownArtifacts
import MarkdownSemantics
import SwiftGFM
import SwiftMD
import SwiftMDTypst

/// Everything a build freezes before it starts.
public struct CompilationRequest: Sendable {
    /// The original source.
    public var source: SourceText
    /// The parse profile, chosen explicitly.
    public var profile: MarkdownParseProfile
    /// Semantic settings. ``SemanticOptions/publication`` reads leading
    /// YAML front matter as metadata; the default, ``SemanticOptions/standard``,
    /// matches `MarkdownSession`, so a session snapshot and a build agree.
    public var options: SemanticOptions
    /// Layout inputs for artwork.
    public var parameters: RenderParameters
    /// Further appearances to draw, such as `[.dark]` beside a light
    /// build. Only providers that depend on
    /// ``LayoutDependency/appearance`` render again; writers receive the
    /// results as appearance variants.
    public var alternateAppearances: [RenderAppearance]
    /// Artifact providers, tried in order for each kind.
    public var providers: [any ArtifactProvider]
    /// Math definitions in source order, nil to disable macros.
    public var mathContext: (any MathContextProvider)?
    /// Preferred artifact formats, most preferred first.
    public var preferredFormats: [String]
    /// Native Typst math, for example Swift Math Engine's TypstEngine via
    /// MarkdownEngineMath. Without it formulas are written as Typst raw TeX
    /// with a diagnostic.
    public var typstMath: TypstWriter.MathRenderer?
    /// Format conversions applied when writing, such as MathML to Office Math.
    public var converters: [ArtifactConverter]
    /// Publication policy.
    public var policy: PublicationPolicy
    /// Work bounds.
    public var budget: ResourceBudget
    /// Free-form build metadata, recorded in the manifest. `title`,
    /// `subtitle`, `author`, `language` and `date` override the document's front matter.
    public var metadata: [String: String]
    /// Trusted CSS added to HTML and EPUB pages, such as
    /// `SwiftMathMLProvider.pageStylesheet` for the MathML it renders.
    public var stylesheets: [String]
    /// The theme of HTML, EPUB, Typst, PDF, LaTeX, DOCX and ODT. In HTML and EPUB its
    /// rules go between the writer's default CSS and ``stylesheets``. A book
    /// has light and dark, and the reading system picks one; every other
    /// document shows the appearance of ``parameters``. LaTeX gets a
    /// `theme.sty` and then needs LuaLaTeX. In DOCX and ODT the theme
    /// becomes the named styles, and its text size replaces that of
    /// ``pageSetup``. Typst gets a `theme.typ`, and PDF is typeset with it.
    /// Fonts are named, not embedded, unless the ``supplement`` has their files. The PDF renderer can also get files of its own.
    public var theme: ResolvedTheme?
    /// The patterns and font files of the ``theme``, which hold what the theme itself can't. HTML and EPUB get both,
    /// Typst and PDF the pattern of a table's header row and the fonts. What a target shows as a plain color or names
    /// without a file is a `theme-loss` warning. Writing throws a `ThemeSupplementError` if this belongs to another
    /// theme. A cache of outputs needs its `digest` beside the `styleIdentity` of the theme.
    public var supplement: ThemeSupplement?
    /// Finds the words of fenced code, for example `SwiftHighlightTokenizer.tokenizer` of MarkdownEngineHighlight.
    /// HTML, EPUB, LaTeX, DOCX and ODT use it when the ``theme`` sets one of the roles `code.keyword` to `code.name`.
    /// Typst finds the words itself.
    /// Otherwise the output stays the same.
    public var codeTokenizer: CodeTokenizer?
    /// Whether title, subtitle, author and date stand before the text. They come from the front matter and
    /// ``metadata``, and only what is given is written. A first heading with the same words stays.
    public var titleBlock: Bool
    /// The table of contents before the text, nil for none. HTML, Typst, PDF, LaTeX, DOCX and ODT have it; an e-book
    /// always has its own.
    public var contents: TableOfContents?
    /// Typesets the Typst project as PDF for ``OutputTarget/pdf``, for
    /// example Swift-Typst via MarkdownEnginePDF. Without it the PDF target
    /// fails with ``PDFRenderingError/unavailable``.
    public var pdf: PDFRenderer?
    /// Page setup of the office and LaTeX targets (DOCX, ODT, LaTeX). The
    /// host owns it, for example from its export settings.
    public var pageSetup: PageSetup

    /// Creates a request.
    public init(
        source: SourceText, profile: MarkdownParseProfile = .viewMarkdownV1, options: SemanticOptions = .standard,
        parameters: RenderParameters = RenderParameters(), alternateAppearances: [RenderAppearance] = [],
        providers: [any ArtifactProvider] = [],
        mathContext: (any MathContextProvider)? = nil, typstMath: TypstWriter.MathRenderer? = nil,
        converters: [ArtifactConverter] = [], preferredFormats: [String] = ["application/mathml+xml", "image/svg+xml", "image/png"],
        policy: PublicationPolicy = .preview, budget: ResourceBudget = .unlimited, metadata: [String: String] = [:],
        stylesheets: [String] = [], theme: ResolvedTheme? = nil, pdf: PDFRenderer? = nil, pageSetup: PageSetup = PageSetup(),
        codeTokenizer: CodeTokenizer? = nil, titleBlock: Bool = false, contents: TableOfContents? = nil,
        supplement: ThemeSupplement? = nil
    ) {
        self.source = source
        self.profile = profile
        self.options = options
        self.parameters = parameters
        self.alternateAppearances = alternateAppearances
        self.providers = providers
        self.mathContext = mathContext
        self.preferredFormats = preferredFormats
        self.typstMath = typstMath
        self.converters = converters
        self.policy = policy
        self.budget = budget
        self.metadata = metadata
        self.stylesheets = stylesheets
        self.theme = theme
        self.supplement = supplement
        self.codeTokenizer = codeTokenizer
        self.titleBlock = titleBlock
        self.contents = contents
        self.pdf = pdf
        self.pageSetup = pageSetup
    }
}

extension ResolvedTheme {
    /// Whether the theme sets a role for single words of code.
    fileprivate var stylesCodeWords: Bool {
        assignedProperties.contains { $0.key.isCodeToken && !$0.value.isEmpty }
    }
}

/// Page setup the office and LaTeX writers share.
public struct PageSetup: Sendable, Hashable {
    /// The paper size.
    public enum Paper: String, Sendable, Hashable, CaseIterable {
        /// ISO A4.
        case a4
        /// US Letter.
        case letter
    }

    /// The paper size.
    public var paper: Paper
    /// Body text size in points (DOCX and ODT).
    public var bodyFontSize: Int
    /// Whether each top-level heading starts a new page (DOCX and ODT).
    public var headingPageBreak: Bool

    /// A page setup; A4, 11 pt, no heading page breaks by default.
    public init(paper: Paper = .a4, bodyFontSize: Int = 11, headingPageBreak: Bool = false) {
        self.paper = paper
        self.bodyFontSize = bodyFontSize
        self.headingPageBreak = headingPageBreak
    }
}

/// An immutable, complete build: snapshot, plan, every resolved artifact and
/// the provider versions that produced them. Writers read only this value.
public struct FrozenBuild: Sendable {
    /// The snapshot that was compiled.
    public let snapshot: DocumentSnapshot
    /// Publication policy.
    public let policy: PublicationPolicy
    /// Layout inputs.
    public let parameters: RenderParameters
    /// Every provider identity offered to the build.
    public let providers: [ProviderIdentity]
    /// Math context provider, if macros were enabled.
    public let mathContextProvider: ProviderIdentity?
    /// Recorded metadata.
    public let metadata: [String: String]
    /// Native Typst math renderer, frozen with the build.
    public let typstMath: TypstWriter.MathRenderer?
    /// Format conversions, frozen with the build.
    public let converters: [ArtifactConverter]
    /// PDF typesetter, frozen with the build.
    public let pdf: PDFRenderer?
    /// Extra page CSS, frozen with the build.
    public let stylesheets: [String]
    /// Theme of the HTML and EPUB pages, frozen with the build.
    public let theme: ResolvedTheme?
    /// Patterns and font files of the theme, frozen with the build.
    public let supplement: ThemeSupplement?
    /// Finds the words of code, nil if the theme doesn't style them.
    public let codeTokenizer: CodeTokenizer?
    /// Whether a title block stands before the text.
    public let titleBlock: Bool
    /// The table of contents before the text, nil for none.
    public let contents: TableOfContents?
    /// Page setup of the office and LaTeX targets, frozen with the build.
    public let pageSetup: PageSetup
    /// Counter values when the build was frozen.
    public let counters: [EngineCounters.Event: Int]
    /// Why the snapshot does not match the request it was built for, or is
    /// provisional: errors under strict publication, warnings in a preview.
    /// The snapshot is authoritative; see ``Compiler/build(_:request:counters:reusing:)``.
    public let inputProblems: [EngineDiagnostic]

    /// Resolved artifacts and their binding.
    public let resolution: ArtifactResolution
    /// The artifact plan.
    public var plan: ArtifactPlan { resolution.plan }
    /// Plans for the alternate appearances.
    public var variants: [RenderAppearance: ArtifactPlan] { resolution.variants }
    /// Result of every plan entry.
    public var results: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] { resolution.results }

    /// The result bound to an occurrence.
    public func result(for occurrence: OccurrenceID) -> Result<RenderedArtifact, ArtifactFailure>? {
        resolution.result(for: occurrence)
    }

    /// Problems that block strict publication: missing, failed or degraded
    /// artifacts, each at its occurrence's location.
    public var blockingProblems: [EngineDiagnostic] { resolution.blockingProblems }

    /// Diagnostics of the snapshot followed by input and artifact problems.
    public var diagnostics: [EngineDiagnostic] {
        snapshot.diagnostics + inputProblems
            + blockingProblems.map {
                EngineDiagnostic(
                    code: $0.code, severity: policy == .strict ? .error : .warning, message: $0.message,
                    span: $0.span, occurrence: $0.occurrence)
            }
    }
}

/// The headless compiler: one parse, a frozen plan, every required artifact
/// resolved before anything is written.
public enum Compiler {
    /// Builds a request.
    ///
    /// - Parameters:
    ///   - request: The frozen inputs.
    ///   - counters: Receives parse, projection and render counts.
    /// - Throws: ``SnapshotError`` when the source cannot be read.
    public static func build(_ request: CompilationRequest, counters: EngineCounters = EngineCounters()) async throws(
        SnapshotError
    ) -> FrozenBuild {
        let snapshot = try DocumentSnapshot.read(
            request.source, revision: DocumentRevision(1), profile: request.profile, options: request.options,
            counters: counters)
        return await build(snapshot, request: request, counters: counters)
    }

    /// Builds an existing snapshot, for example one frozen by an
    /// interactive session. The snapshot is not parsed again.
    ///
    /// The snapshot is authoritative. When its source digest, parse profile
    /// or semantic options differ from the request's, or it is provisional
    /// (an unfinished stream), ``FrozenBuild/inputProblems`` says so:
    /// strict publication refuses, a preview warns.
    ///
    /// - Parameter reusing: Earlier builds of the same publication whose
    ///   successful results are reused where this build needs an equal render
    ///   key, such as formulas shared by HTML, Typst and DOCX. No result
    ///   outlives the call; there is no process-wide cache.
    public static func build(
        _ snapshot: DocumentSnapshot, request: CompilationRequest, counters: EngineCounters = EngineCounters(),
        reusing: [FrozenBuild] = []
    ) async -> FrozenBuild {
        var reusable: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] = [:]
        for earlier in reusing where earlier.snapshot.parseIdentity == snapshot.parseIdentity {
            for (key, result) in earlier.results where reusable[key] == nil { reusable[key] = result }
        }
        let resolution = await ArtifactResolver.resolve(
            snapshot, providers: request.providers, parameters: request.parameters,
            alternateAppearances: request.alternateAppearances, mathContext: request.mathContext,
            preferredFormats: request.preferredFormats, converters: request.converters, policy: request.policy,
            budget: request.budget, counters: counters, reusing: reusable)
        let severity: EngineDiagnostic.Severity = request.policy == .strict ? .error : .warning
        var inputProblems = snapshot.mismatches(source: request.source, profile: request.profile, options: request.options)
            .map { EngineDiagnostic(code: "snapshot-mismatch", severity: severity, message: "The frozen snapshot does not match the request: \($0).") }
        if snapshot.isProvisional {
            inputProblems.append(
                EngineDiagnostic(
                    code: "provisional-source", severity: severity,
                    message: "The snapshot comes from an unfinished stream; its last block may still change."))
        }
        return FrozenBuild(
            snapshot: snapshot, policy: request.policy, parameters: request.parameters,
            providers: request.providers.map(\.identity), mathContextProvider: request.mathContext?.identity,
            metadata: request.metadata, typstMath: request.typstMath, converters: request.converters,
            pdf: request.pdf, stylesheets: request.stylesheets, theme: request.theme, supplement: request.supplement,
            codeTokenizer: request.theme?.stylesCodeWords == true ? request.codeTokenizer : nil,
            titleBlock: request.titleBlock, contents: request.contents, pageSetup: request.pageSetup, counters: counters.snapshot,
            inputProblems: inputProblems, resolution: resolution)
    }

    /// Builds a snapshot once per family of targets that needs different
    /// diagram artwork, for ``Publisher/publish(_:to:)``:
    ///
    /// - pages (HTML, EPUB, text, trace, manifest) with the request's formats,
    ///   normally vector SVG;
    /// - print (Typst, PDF) with vector PDF diagrams, because Typst cannot
    ///   draw SVG labels written as `foreignObject`;
    /// - office (DOCX, ODT) with PDF diagrams and `rasterConverters`, such as
    ///   `PDFRasterConverter.pdfToPNG`, when there are any.
    ///
    /// LaTeX joins the pages: it writes formulas as TeX and diagrams as
    /// source, so it needs no artwork of its own.
    ///
    /// Without diagrams every target shares one build. Later builds reuse
    /// every equal render key of earlier ones, so a formula renders once
    /// per publication. The snapshot is never parsed again.
    public static func buildTargets(
        _ snapshot: DocumentSnapshot, request: CompilationRequest, targets: [OutputTarget],
        rasterConverters: [ArtifactConverter] = [], counters: EngineCounters = EngineCounters()
    ) async -> [(build: FrozenBuild, targets: [OutputTarget])] {
        let hasDiagrams = snapshot.occurrences.contains {
            if case .diagram = $0.kind { true } else { false }
        }
        let print = hasDiagrams ? targets.filter { $0 == .typst || $0 == .pdf } : []
        let office = hasDiagrams && !rasterConverters.isEmpty ? targets.filter { $0 == .docx || $0 == .odt } : []
        let pages = targets.filter { !print.contains($0) && !office.contains($0) }
        let vectorPDF = ["application/mathml+xml", "application/pdf", "image/svg+xml", "image/png"]
        var parts: [(build: FrozenBuild, targets: [OutputTarget])] = []
        if !pages.isEmpty {
            parts.append((await build(snapshot, request: request, counters: counters), pages))
        }
        if !print.isEmpty {
            var printing = request
            printing.preferredFormats = vectorPDF
            parts.append((await build(snapshot, request: printing, counters: counters, reusing: parts.map(\.build)), print))
        }
        if !office.isEmpty {
            var word = request
            word.preferredFormats = vectorPDF
            word.converters = request.converters + rasterConverters
            parts.append((await build(snapshot, request: word, counters: counters, reusing: parts.map(\.build)), office))
        }
        return parts
    }
}
