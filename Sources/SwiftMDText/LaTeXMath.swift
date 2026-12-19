// SPDX-License-Identifier: Apache-2.0

/// Decides whether TeX from a Markdown formula may be written into LaTeX as it is.
///
/// A formula passes only if every command and environment is on an allowlist
/// of math commands from LaTeX, amsmath and amssymb, its braces balance, and
/// it uses printable ASCII without `%`, `#` or `$`. The scan is by Unicode
/// scalar, as TeX reads it. Anything else, including commands that are
/// harmless but unknown here, is left to a picture or to source text.
enum LaTeXMath {
    static func isSafe(_ tex: String) -> Bool {
        let scalars = Array(tex.unicodeScalars)
        var depth = 0
        // The open environments, each with the brace depth it began at.
        var open: [(name: String, depth: Int)] = []
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            switch scalar {
            case "\\":
                guard index + 1 < scalars.count else { return false }
                let first = scalars[index + 1]
                guard isLetter(first) else {
                    // A control symbol: only escaped characters and spacing.
                    guard controlSymbols.contains(first) else { return false }
                    index += 2
                    continue
                }
                var end = index + 1
                while end < scalars.count, isLetter(scalars[end]) { end += 1 }
                let name = String(String.UnicodeScalarView(scalars[(index + 1)..<end]))
                if name == "begin" || name == "end" {
                    guard end < scalars.count, scalars[end] == "{",
                        let close = scalars[end...].firstIndex(of: "}")
                    else { return false }
                    let environment = String(String.UnicodeScalarView(scalars[(end + 1)..<close]))
                    guard environments.contains(environment) else { return false }
                    if name == "begin" {
                        open.append((environment, depth))
                    } else {
                        guard let last = open.popLast(), last.name == environment, last.depth == depth else {
                            return false
                        }
                    }
                    index = close + 1
                    continue
                }
                guard commands.contains(name) else { return false }
                index = end
                continue
            case "{":
                depth += 1
            case "}":
                depth -= 1
                guard depth >= 0 else { return false }
            case "%", "#", "$":
                return false
            case "^":
                // `^^` writes a character by its code, which could hide a command.
                if index + 1 < scalars.count, scalars[index + 1] == "^" { return false }
            case " ", "\t", "\n", "\r":
                break
            default:
                // Printable ASCII only: other characters fail with pdfLaTeX.
                guard (0x21...0x7E).contains(scalar.value) else { return false }
            }
            index += 1
        }
        return depth == 0 && open.isEmpty
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
    }

    /// `\` followed by one of these: escaped characters, spacing and line breaks.
    private static let controlSymbols: Set<Unicode.Scalar> = [
        " ", ",", ";", ":", "!", ">", "{", "}", "|", "\\", "&", "_", "#", "%", "$",
    ]

    /// Environments of LaTeX and amsmath that are valid inside a formula.
    private static let environments: Set<String> = [
        "matrix", "pmatrix", "bmatrix", "Bmatrix", "vmatrix", "Vmatrix", "smallmatrix", "cases", "aligned",
        "alignedat", "gathered", "split", "array", "subarray",
    ]

    /// Math commands of LaTeX, amsmath and amssymb that only typeset.
    private static let commands: Set<String> = {
        let words = """
            alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa varkappa lambda mu nu xi
            pi varpi rho varrho sigma varsigma tau upsilon phi varphi chi psi omega digamma
            Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega
            varGamma varDelta varTheta varLambda varXi varPi varSigma varUpsilon varPhi varPsi varOmega
            frac dfrac tfrac cfrac binom dbinom tbinom sqrt over choose atop substack boxed
            sum prod coprod int iint iiint iiiint idotsint oint bigcup bigcap bigsqcup bigvee bigwedge bigoplus
            bigotimes bigodot biguplus limits nolimits displaylimits
            lim limsup liminf varlimsup varliminf varinjlim varprojlim injlim projlim sup inf max min det gcd Pr
            arg deg dim exp hom ker lg ln log sin cos tan cot sec csc arcsin arccos arctan sinh cosh tanh coth
            mod bmod pmod pod operatorname
            left right middle big Big bigg Bigg bigl Bigl biggl Biggl bigr Bigr biggr Biggr bigm Bigm biggm Biggm
            langle rangle lfloor rfloor lceil rceil lvert rvert lVert rVert vert Vert backslash lbrace rbrace
            lbrack rbrack ulcorner urcorner llcorner lrcorner lgroup rgroup lmoustache rmoustache
            hat widehat tilde widetilde bar overline underline vec dot ddot dddot ddddot acute grave breve check
            mathring overrightarrow overleftarrow overleftrightarrow underrightarrow underleftarrow
            underleftrightarrow overbrace underbrace overset underset stackrel xrightarrow xleftarrow sideset
            mathbb mathcal mathfrak mathrm mathit mathbf mathsf mathtt mathnormal boldsymbol pmb
            text textrm textit textbf textsf texttt textnormal textup textmd mbox
            displaystyle textstyle scriptstyle scriptscriptstyle
            mathop mathbin mathrel mathord mathopen mathclose mathpunct mathinner
            quad qquad enspace thinspace medspace thickspace negthinspace negmedspace negthickspace hspace
            phantom hphantom vphantom smash mathstrut strut hline cline
            cdot cdots ldots dots vdots ddots dotsc dotsb dotsm dotsi dotso ldotp cdotp colon mathellipsis
            times div pm mp ast star circ bullet oplus ominus otimes oslash odot cap cup sqcap sqcup vee wedge
            lor land setminus smallsetminus wr diamond bigtriangleup bigtriangledown triangleleft triangleright
                uplus amalg dagger ddagger ltimes rtimes boxplus boxminus boxtimes boxdot
            dotplus divideontimes centerdot intercal veebar barwedge doublebarwedge Cap Cup curlywedge curlyvee
            leftthreetimes rightthreetimes circledast circledcirc circleddash
            leq le geq ge neq ne equiv approx sim simeq cong propto prec succ preceq succeq ll gg subset supset
            subseteq supseteq sqsubset sqsupset sqsubseteq sqsupseteq in ni notin owns vdash dashv models perp mid
            parallel bowtie smile frown asymp doteq doteqdot not
            leqslant geqslant leqq geqq lesssim gtrsim lessapprox gtrapprox lessgtr gtrless lesseqgtr gtreqless
            nless ngtr nleq ngeq nleqslant ngeqslant lneq gneq lneqq gneqq lnsim gnsim nprec nsucc npreceq nsucceq
            precsim succsim precapprox succapprox subsetneq supsetneq subsetneqq supsetneqq nsubseteq nsupseteq
            Subset Supset subseteqq supseteqq therefore because lll ggg llless gggtr vartriangleleft
            vartriangleright trianglelefteq trianglerighteq ntriangleleft ntriangleright ntrianglelefteq
            ntrianglerighteq nmid nparallel nsim ncong approxeq backsim backsimeq thicksim thickapprox 
            between pitchfork backepsilon varpropto vDash Vdash Vvdash nvdash nvDash nVdash nVDash shortmid
            shortparallel nshortmid nshortparallel risingdotseq fallingdotseq circeq triangleq bumpeq Bumpeq
            eqcirc smallsmile smallfrown
            to gets mapsto longmapsto rightarrow leftarrow Rightarrow Leftarrow leftrightarrow Leftrightarrow
            longrightarrow longleftarrow Longrightarrow Longleftarrow longleftrightarrow Longleftrightarrow iff
            implies impliedby hookrightarrow hookleftarrow uparrow downarrow updownarrow Uparrow Downarrow
            Updownarrow nearrow searrow swarrow nwarrow rightharpoonup rightharpoondown leftharpoonup
            leftharpoondown rightleftharpoons leftrightharpoons leftleftarrows rightrightarrows leftrightarrows
            rightleftarrows upuparrows downdownarrows twoheadrightarrow twoheadleftarrow rightarrowtail
            leftarrowtail looparrowright looparrowleft rightsquigarrow leftrightsquigarrow multimap
            circlearrowleft circlearrowright curvearrowleft curvearrowright Lsh Rsh upharpoonright upharpoonleft
            downharpoonright downharpoonleft restriction nrightarrow nleftarrow nRightarrow nLeftarrow
            nleftrightarrow nLeftrightarrow Lleftarrow Rrightarrow
            infty partial nabla forall exists nexists emptyset varnothing neg lnot top bot angle measuredangle
            sphericalangle triangle triangledown vartriangle blacktriangle blacktriangledown square blacksquare 
             lozenge blacklozenge bigstar clubsuit diamondsuit heartsuit spadesuit flat natural sharp prime
            backprime hbar hslash ell wp Re Im aleph beth gimel daleth imath jmath surd checkmark circledR circledS
            complement mho eth Bbbk Finv Game diagup diagdown
            """
        return Set(words.split(whereSeparator: \.isWhitespace).map(String.init))
    }()
}
