// SPDX-License-Identifier: Apache-2.0

/// MathML that LibreOffice reads completely.
///
/// LibreOffice turns the MathML of a formula object into its own formula
/// language, in which every operator needs an operand on both sides and every
/// growing bracket a partner. Where valid MathML leaves one out, it shows `¿`
/// and can drop the operator, or even the whole formula. This adds what is
/// missing, without a change that other readers would show:
///
/// - an empty `mtext` beside an operator that starts or ends its row, such as
///   the `=` that begins a line of `aligned` or the `+` in `x^+`,
/// - an empty bracket for the single one of `cases`,
/// - a row of its own for a pair of growing brackets inside a longer row.
///
/// Some signs get another form, because LibreOffice would lose them:
///
/// - Bars become the characters it knows as brackets, or text where they don't
///   grow. So do brackets of unlike shape, as in `[0,1)`.
/// - Accents such as `\hat` stand as a sign above their base. LibreOffice 24.2
///   leaves out everything that is marked as an accent.
/// - The letters of a word, which a provider may write one by one, are joined.
enum OfficeMathML {
    /// The markup with these additions, or `markup` itself when it holds
    /// something this doesn't read, such as a comment.
    static func complete(_ markup: String) -> String {
        guard var root = parse(markup) else { return markup }
        complete(&root)
        var result = ""
        write(root, to: &result)
        return result
    }

    private struct Element {
        enum Child {
            case element(Element)
            /// Text as written, with its entities.
            case text(String)
        }
        var name: String
        /// Everything between the name and the end of the tag.
        var attributes = ""
        var children: [Child] = []

        func attribute(_ name: String) -> Substring? {
            var rest = attributes[...]
            while let equals = rest.firstIndex(of: "=") {
                let key = rest[..<equals].filter { !$0.isWhitespace }
                let value = rest[rest.index(after: equals)...].drop { $0.isWhitespace }
                guard let quote = value.first, quote == "\"" || quote == "'" else { return nil }
                let content = value.dropFirst().prefix { $0 != quote }
                if key == name { return content }
                rest = value[content.endIndex...].dropFirst()
            }
            return nil
        }

        var text: String {
            children.map { if case .text(let text) = $0 { text } else { "" } }.joined()
        }
    }

    // MARK: Additions

    /// Elements whose children form a row. The children of the others, such as `mfrac`, have a place each.
    private static let rows: Set<String> = ["math", "mrow", "mstyle", "mtd", "msqrt", "mpadded", "mphantom", "merror", "menclose"]
    private static let scripts: Set<String> = [
        "msup", "msub", "msubsup", "mover", "munder", "munderover", "mfrac", "mroot", "mmultiscripts",
    ]
    private static let blank = Element.Child.element(Element(name: "mtext"))

    private static func bracket(_ form: String) -> Element.Child {
        .element(Element(name: "mo", attributes: " fence=\"true\" stretchy=\"true\" form=\"\(form)\""))
    }

    private static func complete(_ element: inout Element) {
        for index in element.children.indices {
            guard case .element(var child) = element.children[index], !child.name.hasPrefix("annotation") else { continue }
            complete(&child)
            completeBar(&child)
            let standsAlone: Bool =
                if element.name == "semantics" {
                    isOperator(child)
                } else if scripts.contains(element.name) {
                    index == 0
                        ? isInfix(child)
                        : !["accent", "accentunder"].contains { element.attribute($0) == "true" } && isOperator(child)
                } else {
                    false
                }
            if element.name == "semantics", isSum(child) {
                child = Element(name: "mrow", children: [.element(child), blank])
            } else if standsAlone {
                child = Element(name: "mrow", children: [blank, .element(child), blank])
            }
            element.children[index] = .element(child)
        }
        if ["mover", "munder", "munderover"].contains(element.name) { completeAccent(&element) }
        guard rows.contains(element.name) else { return }
        joinText(&element.children)
        completeFixedBrackets(&element.children)
        groupBrackets(&element.children)
        completeOperators(&element.children)
    }

    private static func isInfix(_ element: Element) -> Bool {
        element.name == "mo" && element.attribute("form") == "infix"
    }

    /// Whether an element is a sign such as `+`, and no bracket, sum, accent or prime.
    private static func isOperator(_ element: Element) -> Bool {
        element.name == "mo" && !["fence", "stretchy", "largeop", "accent"].contains { element.attribute($0) == "true" }
            && !["′", "″", "‴", "⁗", "'"].contains(element.text)
    }

    /// LibreOffice leaves out the sign over or under a base that says
    /// anything of `accent`, even `false`. As text it stays, small and centered.
    private static func completeAccent(_ element: inout Element) {
        let isAccent = ["accent", "accentunder"].contains { element.attribute($0) == "true" }
        element.attributes = ""
        guard isAccent else { return }
        for index in element.children.indices.dropFirst() {
            guard case .element(let sign) = element.children[index], sign.name == "mo" else { continue }
            // The arrow of \vec is a combining character, which needs a letter before it.
            let text = sign.text == "\u{20D7}" ? "→" : sign.text
            element.children[index] = .element(Element(name: "mtext", children: [.text(text)]))
        }
        // In a row, so that a script can stand beyond the sign, as over a brace.
        element = Element(name: "mrow", children: [.element(element)])
    }

    /// Whether an element is a sum or an integral, with or without its limits.
    private static func isSum(_ element: Element) -> Bool {
        if element.name == "mo" { return element.attribute("largeop") == "true" }
        guard scripts.contains(element.name), element.name != "mfrac", case .element(let base)? = element.children.first else {
            return false
        }
        return isSum(base)
    }

    /// LibreOffice knows `|` and `‖` as brackets, and `∣` and `∥` only as
    /// relations. A bar that is neither, as in `|x|`, it reads as text.
    private static func completeBar(_ element: inout Element) {
        let bars = ["|": "|", "∣": "|", "‖": "‖", "∥": "‖"]
        guard element.name == "mo", let bar = bars[element.text] else { return }
        if element.attribute("fence") == "true", element.attribute("stretchy") == "true" {
            element.children = [.text(bar)]
        } else if isInfix(element) {
            element.children = [.text(bar == "|" ? "∣" : "∥")]
        } else {
            element = Element(name: "mtext", children: [.text(bar)])
        }
    }

    /// Whether a child takes no part in the formula: a space, or a row of nothing else.
    private static func isEmpty(_ child: Element.Child) -> Bool {
        switch child {
        case .text(let text): text.allSatisfy(\.isWhitespace)
        case .element(let element):
            element.name == "mspace" || (["mrow", "mstyle"].contains(element.name) && element.children.allSatisfy(isEmpty))
        }
    }

    private static func completeOperators(_ children: inout [Element.Child]) {
        var result: [Element.Child] = []
        var needsOperand = true
        for child in children {
            if case .element(let element) = child, isInfix(element) {
                if needsOperand { result.append(blank) }
                needsOperand = true
            } else if !isEmpty(child) {
                needsOperand = false
            }
            result.append(child)
        }
        let content = children.filter { !isEmpty($0) }
        // A sign with nothing after it is no prefix, whatever it is called.
        if case .element(let last)? = content.last, isInfix(last) || isOperator(last) || isSum(last) {
            if content.count == 1, isOperator(last), !isInfix(last) { result.insert(blank, at: 0) }
            result.append(blank)
        }
        children = result
    }

    private static func isBracket(_ child: Element.Child) -> Bool {
        guard case .element(let element) = child, element.name == "mo" else { return false }
        return element.attribute("fence") == "true" && element.attribute("stretchy") == "true"
    }

    /// Brackets that don't grow need a partner of the same shape in their row.
    private static func completeFixedBrackets(_ children: inout [Element.Child]) {
        let partners: [String: String] = [")": "(", "]": "[", "}": "{", "⟩": "⟨", "⌉": "⌈", "⌋": "⌊"]
        var open: [(index: Int, sign: String)] = []
        var single: [Int] = []
        for index in children.indices where !isBracket(children[index]) {
            guard case .element(let element) = children[index], element.name == "mo" else { continue }
            let sign = element.text
            if let partner = partners[sign] {
                if let last = open.popLast() {
                    if last.sign != partner { single += [last.index, index] }
                } else {
                    single.append(index)
                }
            } else if partners.values.contains(sign) {
                open.append((index, sign))
            }
        }
        for index in single + open.map(\.index) {
            guard case .element(let element) = children[index] else { continue }
            children[index] = .element(Element(name: "mtext", children: element.children))
        }
    }

    /// LibreOffice looks for growing brackets only at the two ends of a row.
    private static func groupBrackets(_ children: inout [Element.Child]) {
        let brackets = children.indices.filter { isBracket(children[$0]) }
        guard let first = brackets.first, let last = brackets.last else { return }
        let content = children.indices.filter { !isEmpty(children[$0]) }
        if brackets.count == 1 {
            // `cases` has only the left one, and LibreOffice would repeat it on the right.
            if first == content.first {
                children.append(bracket("postfix"))
            } else if first != content.last, case .element(let middle) = children[first] {
                // \middle, which the row around it doesn't know.
                children[first] = .element(Element(name: "mtext", children: middle.children))
            }
            return
        }
        // \left and \right already give a row of their own.
        if first == content.first, last == content.last { return }
        guard brackets.count.isMultiple(of: 2) else { return }
        var open: [Int] = []
        var pairs: [ClosedRange<Int>] = []
        for index in brackets {
            guard case .element(let element) = children[index] else { continue }
            let sign = element.text
            let closes = ")]}⟩⌉⌋".contains(sign) || (!"([{⟨⌈⌊".contains(sign) && !open.isEmpty)
            if closes {
                guard let start = open.popLast() else { return }
                if open.isEmpty { pairs.append(start...index) }
            } else {
                open.append(index)
            }
        }
        guard open.isEmpty else { return }
        for pair in pairs.reversed() {
            var row = Element(name: "mrow", children: Array(children[pair]))
            // The operators between the brackets are complete in themselves;
            // pairs inside this one get their row here.
            var inner = Array(row.children.dropFirst().dropLast())
            groupBrackets(&inner)
            row.children = [row.children[0]] + inner + [row.children[row.children.count - 1]]
            children.replaceSubrange(pair, with: [.element(row)])
        }
    }

    private static func joinText(_ children: inout [Element.Child]) {
        var result: [Element.Child] = []
        for child in children {
            if case .element(let next) = child, next.name == "mtext", !next.children.isEmpty,
                case .element(var last)? = result.last, last.name == "mtext", last.attributes == next.attributes
            {
                last.children += next.children
                result[result.count - 1] = .element(last)
            } else {
                result.append(child)
            }
        }
        children = result
    }

    // MARK: Markup

    /// How deep elements may stand inside each other before the markup is left as it is.
    private static let maximumDepth = 256

    /// Reads bytes, because a combining character after `>` is one `Character` with it.
    private static func parse(_ markup: String) -> Element? {
        let bytes = Array(markup.utf8)
        func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        var open: [Element] = []
        var position = 0
        while let start = bytes[position...].firstIndex(of: UInt8(ascii: "<")) {
            if start > position {
                let text = string(position..<start)
                if open.isEmpty {
                    guard text.allSatisfy(\.isWhitespace) else { return nil }
                } else {
                    open[open.count - 1].children.append(.text(text))
                }
            }
            // A quoted value may hold `>`.
            var end = start + 1
            var quote: UInt8?
            while end < bytes.count, quote != nil || bytes[end] != UInt8(ascii: ">") {
                if quote == bytes[end] {
                    quote = nil
                } else if quote == nil, bytes[end] == UInt8(ascii: "\"") || bytes[end] == UInt8(ascii: "'") {
                    quote = bytes[end]
                }
                end += 1
            }
            guard end < bytes.count else { return nil }
            var tag = string(start + 1..<end)
            position = end + 1
            if tag.hasPrefix("!") || tag.hasPrefix("?") { return nil }
            var closed: Element?
            if tag.hasPrefix("/") {
                guard let element = open.popLast(), element.name == tag.dropFirst().filter({ !$0.isWhitespace }) else { return nil }
                closed = element
            } else {
                let isClosed = tag.hasSuffix("/")
                if isClosed { tag.removeLast() }
                let name = tag.prefix { !$0.isWhitespace }
                let element = Element(name: String(name), attributes: String(tag[name.endIndex...]))
                if isClosed { closed = element } else { open.append(element) }
            }
            guard open.count < maximumDepth else { return nil }
            if let closed {
                if open.isEmpty { return string(position..<bytes.count).allSatisfy(\.isWhitespace) ? closed : nil }
                open[open.count - 1].children.append(.element(closed))
            }
        }
        return nil
    }

    private static func write(_ element: Element, to result: inout String) {
        result += "<\(element.name)\(element.attributes)>"
        for child in element.children {
            switch child {
            case .text(let text): result += text
            case .element(let element): write(element, to: &result)
            }
        }
        result += "</\(element.name)>"
    }
}
