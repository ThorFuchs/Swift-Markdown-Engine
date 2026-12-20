// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Converts Presentation MathML, as Swift Math Engine writes it, to one
/// Office Math (`<m:oMath>`) element: a native, editable Word equation.
///
/// The conversion is structural and covers the Presentation MathML the
/// engine emits for everyday notation: tokens, rows, scripts, fractions,
/// radicals, n-ary operators, accents, limits, fences and matrices. An
/// element it cannot represent makes the whole conversion fail, so a writer
/// reports a loss instead of writing a wrong equation.
public enum MathMLToOMML {
    /// The converter for `CompilationRequest/converters`.
    public static let converter = ArtifactConverter(
        from: "application/mathml+xml", to: "application/omml+xml",
        identity: ProviderIdentity(name: "MathMLToOMML", version: "1")
    ) { bytes in
        (try? convert(String(decoding: bytes, as: UTF8.self))).map { Array($0.utf8) }
    }

    /// Why a formula has no Office Math form.
    public enum Failure: Error, Sendable, Hashable {
        /// The input is not well-formed XML.
        case malformed
        /// An element without an Office Math counterpart.
        case unsupported(String)
    }

    /// The `<m:oMath>` element for a MathML `<math>` element.
    public static func convert(_ mathML: String) throws(Failure) -> String {
        let root = try parse(mathML)
        guard root.name == "math" else { throw .unsupported(root.name) }
        return "<m:oMath>" + (try children(of: root)) + "</m:oMath>"
    }

    // MARK: Tree

    final class Node {
        let name: String
        let attributes: [String: String]
        var children: [Node] = []
        var text = ""
        init(name: String, attributes: [String: String]) {
            self.name = name
            self.attributes = attributes
        }
    }

    final class Builder: NSObject, XMLParserDelegate {
        var stack: [Node] = []
        var root: Node?
        func parser(
            _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
        ) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            let node = Node(name: local, attributes: attributeDict)
            stack.last?.children.append(node)
            stack.append(node)
        }
        func parser(
            _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?
        ) {
            let node = stack.removeLast()
            if stack.isEmpty { root = node }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.text += string
        }
    }

    static func parse(_ markup: String) throws(Failure) -> Node {
        let parser = XMLParser(data: Data(markup.utf8))
        let builder = Builder()
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else { throw .malformed }
        return root
    }

    // MARK: Conversion

    static let naryOperators: Set<String> = ["∑", "∏", "∐", "∫", "∬", "∭", "∮", "⋃", "⋂", "⋁", "⋀", "⨁", "⨂", "⨀"]

    /// Converts children in order; an n-ary operator takes the element
    /// after it as its operand, as Word expects.
    static func children(of node: Node) throws(Failure) -> String {
        var result = ""
        var index = 0
        let parts = node.children.filter { !["annotation", "annotation-xml", "mspace"].contains($0.name) }
        while index < parts.count {
            let child = parts[index]
            if isNary(child), index + 1 < parts.count {
                result += try element(child, operand: try element(parts[index + 1]))
                index += 2
            } else {
                result += try element(child)
                index += 1
            }
        }
        return result
    }

    static func isNary(_ node: Node) -> Bool {
        let base: Node?
        switch node.name {
        case "mo": base = node
        case "msub", "msup", "msubsup", "munder", "mover", "munderover": base = node.children.first
        default: base = nil
        }
        guard let base, base.name == "mo" else { return false }
        return naryOperators.contains(base.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func argument(_ node: Node?) throws(Failure) -> String {
        guard let node else { return "" }
        return try element(node)
    }

    static func element(_ node: Node, operand: String = "") throws(Failure) -> String {
        let parts = node.children
        if node.name == "mo", isNary(node), !operand.isEmpty {
            return try naryScripts(base: node, sub: nil, sup: nil, operand: operand) ?? ""
        }
        switch node.name {
        case "semantics":
            // The first child is the presentation; annotations are dropped.
            return try argument(parts.first)
        case "annotation", "annotation-xml", "mspace", "none", "mprescripts":
            return ""
        case "mrow":
            if let delimited = try delimiter(node) { return delimited }
            return try children(of: node)
        case "mstyle", "mpadded", "merror", "menclose", "math", "mtd", "mlabeledtr":
            return try children(of: node)
        case "mphantom":
            return "<m:phant><m:e>\(try children(of: node))</m:e></m:phant>"
        case "mi":
            let text = node.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let upright = node.attributes["mathvariant"] == "normal" || text.count > 1
            return run(text, style: upright ? "p" : nil)
        case "mn", "mo":
            return run(node.text.trimmingCharacters(in: .whitespacesAndNewlines), style: "p")
        case "mtext", "ms":
            return run(node.text, style: nil, normalText: true)
        case "msup":
            guard parts.count == 2 else { throw .unsupported("msup arity") }
            if let nary = try naryScripts(base: parts[0], sub: nil, sup: parts[1], operand: operand) { return nary }
            return "<m:sSup><m:e>\(try element(parts[0]))</m:e><m:sup>\(try element(parts[1]))</m:sup></m:sSup>"
        case "msub":
            guard parts.count == 2 else { throw .unsupported("msub arity") }
            if let nary = try naryScripts(base: parts[0], sub: parts[1], sup: nil, operand: operand) { return nary }
            return "<m:sSub><m:e>\(try element(parts[0]))</m:e><m:sub>\(try element(parts[1]))</m:sub></m:sSub>"
        case "msubsup":
            guard parts.count == 3 else { throw .unsupported("msubsup arity") }
            if let nary = try naryScripts(base: parts[0], sub: parts[1], sup: parts[2], operand: operand) { return nary }
            return "<m:sSubSup><m:e>\(try element(parts[0]))</m:e><m:sub>\(try element(parts[1]))</m:sub>"
                + "<m:sup>\(try element(parts[2]))</m:sup></m:sSubSup>"
        case "munderover":
            guard parts.count == 3 else { throw .unsupported("munderover arity") }
            if let nary = try naryScripts(base: parts[0], sub: parts[1], sup: parts[2], limits: true, operand: operand) { return nary }
            return "<m:limUpp><m:e><m:limLow><m:e>\(try element(parts[0]))</m:e><m:lim>\(try element(parts[1]))"
                + "</m:lim></m:limLow></m:e><m:lim>\(try element(parts[2]))</m:lim></m:limUpp>"
        case "munder":
            guard parts.count == 2 else { throw .unsupported("munder arity") }
            if let nary = try naryScripts(base: parts[0], sub: parts[1], sup: nil, limits: true, operand: operand) { return nary }
            return "<m:limLow><m:e>\(try element(parts[0]))</m:e><m:lim>\(try element(parts[1]))</m:lim></m:limLow>"
        case "mover":
            guard parts.count == 2 else { throw .unsupported("mover arity") }
            if let nary = try naryScripts(base: parts[0], sub: nil, sup: parts[1], limits: true, operand: operand) { return nary }
            if node.attributes["accent"] == "true", parts[1].name == "mo" {
                let mark = attribute(parts[1].text.trimmingCharacters(in: .whitespacesAndNewlines))
                return "<m:acc><m:accPr><m:chr m:val=\"\(mark)\"/></m:accPr><m:e>\(try element(parts[0]))</m:e></m:acc>"
            }
            return "<m:limUpp><m:e>\(try element(parts[0]))</m:e><m:lim>\(try element(parts[1]))</m:lim></m:limUpp>"
        case "mfrac":
            guard parts.count == 2 else { throw .unsupported("mfrac arity") }
            let bar = node.attributes["linethickness"].map { $0 == "0" || $0 == "0px" || $0 == "0em" } ?? false
            let properties = bar ? "<m:fPr><m:type m:val=\"noBar\"/></m:fPr>" : ""
            return "<m:f>\(properties)<m:num>\(try element(parts[0]))</m:num><m:den>\(try element(parts[1]))</m:den></m:f>"
        case "msqrt":
            return "<m:rad><m:radPr><m:degHide m:val=\"1\"/></m:radPr><m:deg/><m:e>\(try children(of: node))</m:e></m:rad>"
        case "mroot":
            guard parts.count == 2 else { throw .unsupported("mroot arity") }
            return "<m:rad><m:deg>\(try element(parts[1]))</m:deg><m:e>\(try element(parts[0]))</m:e></m:rad>"
        case "mfenced":
            let open = attribute(node.attributes["open"] ?? "(")
            let close = attribute(node.attributes["close"] ?? ")")
            return "<m:d><m:dPr><m:begChr m:val=\"\(open)\"/><m:endChr m:val=\"\(close)\"/></m:dPr>"
                + (try parts.map { child throws(Failure) in "<m:e>\(try element(child))</m:e>" }.joined()) + "</m:d>"
        case "mtable":
            var rows = ""
            for row in parts {
                guard row.name == "mtr" || row.name == "mlabeledtr" else { throw .unsupported("mtable child \(row.name)") }
                var cells = ""
                for cell in row.children { cells += "<m:e>\(try element(cell))</m:e>" }
                rows += "<m:mr>\(cells)</m:mr>"
            }
            return "<m:m>\(matrixProperties(parts))\(rows)</m:m>"
        default:
            throw .unsupported(node.name)
        }
    }

    /// A row bracketed by stretchy fences (`\left( … \right)`, `pmatrix`,
    /// `cases`) as an Office Math delimiter, so Word grows the brackets with
    /// their content. Plain runs would keep them at text size. A missing
    /// closing fence (`cases`, `\right.`) becomes an empty end character.
    static func delimiter(_ node: Node) throws(Failure) -> String? {
        let parts = node.children.filter { !["annotation", "annotation-xml", "mspace"].contains($0.name) }
        func isStretchyFence(_ node: Node?) -> Bool {
            guard let node, node.name == "mo" else { return false }
            return node.attributes["stretchy"] == "true" && node.attributes["fence"] == "true"
        }
        guard parts.count >= 2, isStretchyFence(parts.first) else { return nil }
        let open = parts[0].text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasClose = isStretchyFence(parts.last)
        let close = hasClose ? parts[parts.count - 1].text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let inner = Node(name: "mrow", attributes: [:])
        inner.children = Array(parts[1..<(hasClose ? parts.count - 1 : parts.count)])
        guard !inner.children.isEmpty else { return nil }
        return "<m:d><m:dPr><m:begChr m:val=\"\(attribute(open))\"/><m:endChr m:val=\"\(attribute(close))\"/></m:dPr>"
            + "<m:e>\(try children(of: inner))</m:e></m:d>"
    }

    /// Column alignment of a matrix from its first row's cell styles
    /// (`text-align` as Swift Math Engine writes it), so `aligned` and
    /// `cases` keep their left and right columns.
    static func matrixProperties(_ rows: [Node]) -> String {
        guard let first = rows.first else { return "" }
        var columns: [String] = []
        for cell in first.children where cell.name == "mtd" {
            let style = (cell.attributes["style"] ?? "") + ";" + (cell.attributes["columnalign"].map { "text-align:\($0)" } ?? "")
            if style.contains("text-align:left") {
                columns.append("left")
            } else if style.contains("text-align:right") {
                columns.append("right")
            } else {
                columns.append("center")
            }
        }
        guard columns.contains(where: { $0 != "center" }) else { return "" }
        let entries = columns.map {
            "<m:mc><m:mcPr><m:count m:val=\"1\"/><m:mcJc m:val=\"\($0)\"/></m:mcPr></m:mc>"
        }
        return "<m:mPr><m:mcs>\(entries.joined())</m:mcs></m:mPr>"
    }

    /// An n-ary operator such as `∑` with its limits, when `base` is one.
    static func naryScripts(base: Node, sub: Node?, sup: Node?, limits: Bool = false, operand: String = "")
        throws(Failure) -> String?
    {
        let symbol = base.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard base.name == "mo", naryOperators.contains(symbol) else { return nil }
        let location = limits || symbol == "∑" || symbol == "∏" ? "undOvr" : "subSup"
        var properties = "<m:chr m:val=\"\(attribute(symbol))\"/><m:limLoc m:val=\"\(location)\"/>"
        if sub == nil { properties += "<m:subHide m:val=\"1\"/>" }
        if sup == nil { properties += "<m:supHide m:val=\"1\"/>" }
        return "<m:nary><m:naryPr>\(properties)</m:naryPr><m:sub>\(try argument(sub))</m:sub>"
            + "<m:sup>\(try argument(sup))</m:sup><m:e>\(operand)</m:e></m:nary>"
    }

    static func run(_ text: String, style: String?, normalText: Bool = false) -> String {
        guard !text.isEmpty else { return "" }
        var properties = ""
        if normalText { properties = "<m:rPr><m:nor/></m:rPr>" } else if let style {
            properties = "<m:rPr><m:sty m:val=\"\(style)\"/></m:rPr>"
        }
        let space = text.first == " " || text.last == " " ? " xml:space=\"preserve\"" : ""
        return "<m:r>\(properties)<m:t\(space)>\(escape(text))</m:t></m:r>"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func attribute(_ text: String) -> String {
        escape(text).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
