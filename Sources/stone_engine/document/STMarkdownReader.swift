/*
STMarkdownReader.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

/// Reads Markdown into its blocks and the inlines in them, as CommonMark and
/// GitHub's tables and strikethrough write them.
///
/// The engine's own reader, so that Markdown is read alike wherever the
/// engine runs: Apple's Foundation has a reader, and no other Foundation does.
/// What the engine does not set is read and left out: the language of a block
/// of code, a thematic break, the title of a link. HTML is read as the text it
/// is written in
struct STMarkdownReader {
    /// A block of the text
    indirect enum Block: Equatable {
        /// A paragraph, in its source, to be read for its inlines
        case paragraph(String)
        /// A heading, in its source
        case heading(String)
        /// A block of code, its lines as they are written
        case code(String)
        case quote([Block])
        /// A list: each item the blocks in it
        case list(isOrdered: Bool, start: Int, items: [[Block]])
        /// A table: its rows, each cell in its source, the first of them the head
        case table(alignments: [STTextAlign?], rows: [[String]])
        case thematicBreak
    }

    /// What a paragraph is made of
    indirect enum Inline: Equatable {
        case text(String)
        /// The end of a line of the source, read as a space between words
        case softBreak
        case lineBreak
        case code(String)
        case emphasis([Inline])
        case strong([Inline])
        case strikethrough([Inline])
        case link(destination: String, [Inline])
        /// An image, which is set as the text written for it
        case image([Inline])
    }

    /// The blocks of the text
    private(set) var blocks = [Block]()

    /// Where the links that name a reference lead, by the reference
    private var references = [String: String]()

    init(text: String) {
        // Lines, however they end
        let normalized = text.replacingLineEnds()
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map { Self.expandingTabs(String($0)) }
        blocks = parseBlocks(lines)
    }

    //--------------------------------------------------------------//
    // MARK: - Blocks
    //--------------------------------------------------------------//

    private mutating func parseBlocks(_ lines: [String]) -> [Block] {
        var blocks = [Block]()
        var paragraph = [String]()
        var index = 0

        func flush(_ reader: inout STMarkdownReader) {
            guard !paragraph.isEmpty else { return }
            let source = reader.takingReferences(from: paragraph)
            paragraph = []
            guard !source.isEmpty else { return }
            blocks.append(.paragraph(source))
        }

        while index < lines.count {
            let line = lines[index]

            // A blank line ends a paragraph
            if Self.isBlank(line) {
                flush(&self)
                index += 1
                continue
            }

            let indent = Self.indentation(of: line)

            // Code set in by four spaces, where it does not go on a paragraph
            if indent >= 4 && paragraph.isEmpty {
                var code = [String]()
                while index < lines.count, Self.isBlank(lines[index]) || Self.indentation(of: lines[index]) >= 4 {
                    code.append(Self.removingIndentation(lines[index], upTo: 4))
                    index += 1
                }
                while let last = code.last, Self.isBlank(last) { code.removeLast() }
                blocks.append(.code(code.joined(separator: "\n")))
                continue
            }

            if indent < 4 {
                let content = String(line.dropFirst(indent))

                // A line of = or - under a paragraph makes it a heading
                if !paragraph.isEmpty, Self.isSetextUnderline(content) {
                    let source = takingReferences(from: paragraph)
                    paragraph = []
                    if source.isEmpty {
                        paragraph.append(line)
                    }
                    else {
                        blocks.append(.heading(source))
                    }
                    index += 1
                    continue
                }

                // A fenced block of code
                if let fence = Self.fence(content) {
                    flush(&self)
                    index += 1
                    var code = [String]()
                    while index < lines.count {
                        let codeLine = lines[index]
                        index += 1
                        if Self.closesFence(codeLine, fence: fence) { break }
                        code.append(Self.removingIndentation(codeLine, upTo: indent))
                    }
                    blocks.append(.code(code.joined(separator: "\n")))
                    continue
                }

                // A heading
                if let heading = Self.atxHeading(content) {
                    flush(&self)
                    blocks.append(.heading(heading))
                    index += 1
                    continue
                }

                // A thematic break
                if Self.isThematicBreak(content) {
                    flush(&self)
                    blocks.append(.thematicBreak)
                    index += 1
                    continue
                }

                // A quotation: its lines, and those that go on its paragraph
                if content.hasPrefix(">") {
                    flush(&self)
                    var inner = [String]()
                    while index < lines.count {
                        let quoteLine = lines[index]
                        if let quoted = Self.quoted(quoteLine) {
                            inner.append(quoted)
                        }
                        else if !Self.isBlank(quoteLine), let last = inner.last, !Self.isBlank(last), !Self.startsBlock(quoteLine) {
                            inner.append(quoteLine)
                        }
                        else {
                            break
                        }
                        index += 1
                    }
                    blocks.append(.quote(parseBlocks(inner)))
                    continue
                }

                // A list. Within a paragraph only a bullet with something after
                // it, or the number 1, begins one
                if let marker = Self.listMarker(line),
                   paragraph.isEmpty || (!marker.content.isEmpty && (!marker.isOrdered || marker.number == 1)) {
                    flush(&self)
                    index = parseList(lines, from: index, marker: marker, into: &blocks)
                    continue
                }

                // A table: a row, and a row of dashes under it with as many cells
                if paragraph.isEmpty, index + 1 < lines.count, line.contains("|"),
                   let alignments = Self.delimiterRow(lines[index + 1]),
                   Self.cells(of: line).count == alignments.count {
                    var rows = [Self.cells(of: line)]
                    index += 2
                    while index < lines.count, !Self.isBlank(lines[index]), !Self.startsBlock(lines[index]) {
                        rows.append(Self.cells(of: lines[index]))
                        index += 1
                    }
                    blocks.append(.table(alignments: alignments, rows: rows))
                    continue
                }
            }

            // The paragraph goes on
            paragraph.append(line)
            index += 1
        }
        flush(&self)
        return blocks
    }

    /// Reads the items of a list from the line its first marker is on, and
    /// says the line after it
    private mutating func parseList(_ lines: [String], from start: Int, marker first: ListMarker, into blocks: inout [Block]) -> Int {
        var items = [[String]]()
        var item = [first.content]
        var contentIndent = first.contentIndent
        var isAfterBlank = false
        var index = start + 1
        while index < lines.count {
            let line = lines[index]

            // A blank line, which the item may go on after
            if Self.isBlank(line) {
                item.append("")
                isAfterBlank = true
                index += 1
                continue
            }

            // Set in as far as the item's content: still in it
            if Self.indentation(of: line) >= contentIndent {
                item.append(Self.removingIndentation(line, upTo: contentIndent))
                isAfterBlank = false
                index += 1
                continue
            }

            // The next item of the same list
            if let marker = Self.listMarker(line), marker.isOrdered == first.isOrdered, marker.character == first.character,
               !Self.isThematicBreak(String(line.dropFirst(Self.indentation(of: line)))) {
                items.append(item)
                item = [marker.content]
                contentIndent = marker.contentIndent
                isAfterBlank = false
                index += 1
                continue
            }

            // A line going on the paragraph the item ends with
            if !isAfterBlank, !Self.startsBlock(line), let last = item.last, !Self.isBlank(last) {
                item.append(String(line.dropFirst(Self.indentation(of: line))))
                index += 1
                continue
            }
            break
        }
        items.append(item)

        blocks.append(.list(isOrdered: first.isOrdered, start: first.number, items: items.map { parseBlocks($0) }))
        return index
    }

    /// The source of a paragraph, with the references it begins with taken
    /// into those the links may name
    private mutating func takingReferences(from lines: [String]) -> String {
        var rest = lines[...]
        while let line = rest.first, let (label, destination) = Self.reference(line) {
            if references[label] == nil {
                references[label] = destination
            }
            rest = rest.dropFirst()
        }
        var source = rest.map { String($0.drop { $0 == " " }) }.joined(separator: "\n")
        while let last = source.last, last == " " || last == "\t" { source.removeLast() }
        return source
    }

    //--------------------------------------------------------------//
    // MARK: - Lines
    //--------------------------------------------------------------//

    /// A line with the tabs it begins with made the spaces they stand for
    private static func expandingTabs(_ line: String) -> String {
        guard line.contains("\t") else { return line }
        var result = ""
        var column = 0
        var isLeading = true
        for character in line {
            if isLeading, character == "\t" {
                let width = 4 - column % 4
                result += String(repeating: " ", count: width)
                column += width
                continue
            }
            if character != " " { isLeading = false }
            result.append(character)
            column += 1
        }
        return result
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// How many spaces a line begins with
    private static func indentation(of line: String) -> Int {
        var count = 0
        for character in line {
            guard character == " " else { break }
            count += 1
        }
        return count
    }

    private static func removingIndentation(_ line: String, upTo count: Int) -> String {
        String(line.dropFirst(min(count, indentation(of: line))))
    }

    /// Whether a line begins a block that ends a paragraph
    private static func startsBlock(_ line: String) -> Bool {
        let indent = indentation(of: line)
        guard indent < 4 else { return false }
        let content = String(line.dropFirst(indent))
        return content.hasPrefix(">") || fence(content) != nil || atxHeading(content) != nil
            || isThematicBreak(content) || listMarker(line) != nil
    }

    private static func atxHeading(_ content: String) -> String? {
        let hashes = content.prefix { $0 == "#" }.count
        guard (1 ... 6).contains(hashes) else { return nil }
        var rest = content.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }

        // Without the hashes that may close it
        rest = rest.drop { $0 == " " || $0 == "\t" }
        while let last = rest.last, last == " " || last == "\t" { rest = rest.dropLast() }
        let closing = rest.reversed().prefix { $0 == "#" }.count
        if closing == rest.count {
            rest = rest.dropLast(closing)
        }
        else if closing > 0, rest.dropLast(closing).last == " " {
            rest = rest.dropLast(closing)
        }
        while let last = rest.last, last == " " || last == "\t" { rest = rest.dropLast() }
        return String(rest)
    }

    private static func isSetextUnderline(_ content: String) -> Bool {
        let trimmed = content.trimmingTrailingSpaces()
        guard let first = trimmed.first, first == "=" || first == "-" else { return false }
        return trimmed.allSatisfy { $0 == first }
    }

    private static func isThematicBreak(_ content: String) -> Bool {
        guard let first = content.first, first == "-" || first == "*" || first == "_" else { return false }
        var count = 0
        for character in content {
            if character == first { count += 1 }
            else if character != " " && character != "\t" { return false }
        }
        return count >= 3
    }

    /// The fence a block of code begins with
    private struct Fence {
        var character: Character
        var count: Int
    }

    private static func fence(_ content: String) -> Fence? {
        guard let first = content.first, first == "`" || first == "~" else { return nil }
        let count = content.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        if first == "`", content.dropFirst(count).contains("`") { return nil }
        return Fence(character: first, count: count)
    }

    private static func closesFence(_ line: String, fence: Fence) -> Bool {
        let indent = indentation(of: line)
        guard indent < 4 else { return false }
        let content = line.dropFirst(indent)
        let count = content.prefix { $0 == fence.character }.count
        return count >= fence.count && content.dropFirst(count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// A line of a quotation without the mark it begins with
    private static func quoted(_ line: String) -> String? {
        let indent = indentation(of: line)
        guard indent < 4 else { return nil }
        var content = line.dropFirst(indent)
        guard content.first == ">" else { return nil }
        content = content.dropFirst()
        if content.first == " " { content = content.dropFirst() }
        return String(content)
    }

    /// The mark an item of a list begins with
    struct ListMarker {
        var isOrdered: Bool
        /// The bullet, or what follows the number
        var character: Character
        var number: Int
        /// How far in the content of the item is set
        var contentIndent: Int
        /// The content on the marker's line
        var content: String
    }

    private static func listMarker(_ line: String) -> ListMarker? {
        let indent = indentation(of: line)
        guard indent < 4 else { return nil }
        let content = Array(line.dropFirst(indent))
        guard let first = content.first else { return nil }

        // A bullet, or a number and what follows it
        var isOrdered = false
        var character = first
        var number = 1
        var width = 1
        if first == "-" || first == "+" || first == "*" {
            // As it is
        }
        else if first.isASCII, first.isNumber {
            let digits = content.prefix { $0.isASCII && $0.isNumber }
            guard digits.count <= 9, digits.count < content.count else { return nil }
            let delimiter = content[digits.count]
            guard delimiter == "." || delimiter == ")" else { return nil }
            isOrdered = true
            character = delimiter
            number = Int(String(digits)) ?? 1
            width = digits.count + 1
        }
        else {
            return nil
        }

        // Spaces after it, or nothing
        let rest = content[width...]
        if rest.isEmpty {
            return ListMarker(isOrdered: isOrdered, character: character, number: number, contentIndent: indent + width + 1, content: "")
        }
        guard rest.first == " " || rest.first == "\t" else { return nil }
        let spaces = rest.prefix { $0 == " " }.count
        let text = String(rest.dropFirst(spaces))
        if text.isEmpty || spaces > 4 {
            return ListMarker(isOrdered: isOrdered, character: character, number: number, contentIndent: indent + width + 1, content: String(rest.dropFirst(1)))
        }
        return ListMarker(isOrdered: isOrdered, character: character, number: number, contentIndent: indent + width + spaces, content: text)
    }

    /// The cells of a row of a table, in their source
    private static func cells(of line: String) -> [String] {
        var content = Substring(line.trimmingTrailingSpaces()).drop { $0 == " " }
        if content.first == "|" { content = content.dropFirst() }
        if content.last == "|", !content.hasSuffix("\\|") { content = content.dropLast() }

        var cells = [String]()
        var cell = ""
        var isEscaped = false
        for character in content {
            if isEscaped {
                if character != "|" { cell.append("\\") }
                cell.append(character)
                isEscaped = false
            }
            else if character == "\\" {
                isEscaped = true
            }
            else if character == "|" {
                cells.append(cell.trimmingSpaces())
                cell = ""
            }
            else {
                cell.append(character)
            }
        }
        if isEscaped { cell.append("\\") }
        cells.append(cell.trimmingSpaces())
        return cells
    }

    /// How the columns are aligned, where a line is the row of dashes under
    /// the head of a table
    private static func delimiterRow(_ line: String) -> [STTextAlign?]? {
        guard indentation(of: line) < 4, line.contains("-") else { return nil }
        let cells = cells(of: line)
        var alignments = [STTextAlign?]()
        for cell in cells {
            let isLeft = cell.hasPrefix(":")
            let isRight = cell.hasSuffix(":")
            let dashes = cell.dropFirst(isLeft ? 1 : 0).dropLast(isRight && cell.count > 1 ? 1 : 0)
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            alignments.append(isLeft && isRight ? .center : isRight ? .trailng : nil)
        }
        return alignments
    }

    /// A line naming where a reference leads: `[name]: destination "title"`
    private static func reference(_ line: String) -> (label: String, destination: String)? {
        let characters = Array(line.drop { $0 == " " })
        guard characters.first == "[", let close = characters.firstIndex(of: "]"),
              close > 1, close + 1 < characters.count, characters[close + 1] == ":"
        else { return nil }
        let label = normalizedLabel(String(characters[1 ..< close]))
        var index = close + 2
        while index < characters.count, characters[index] == " " { index += 1 }
        guard index < characters.count, let (destination, end) = linkDestination(characters, from: index) else { return nil }

        // Only a title may follow
        let rest = String(characters[end...]).trimmingSpaces()
        guard rest.isEmpty || (rest.count >= 2 && (rest.hasPrefix("\"") || rest.hasPrefix("'") || rest.hasPrefix("("))) else { return nil }
        return (label, destination)
    }

    private static func normalizedLabel(_ label: String) -> String {
        label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    //--------------------------------------------------------------//
    // MARK: - Inlines
    //--------------------------------------------------------------//

    /// A run of `*`, `_` or `~`, which may open or close emphasis
    private final class Delimiter {
        let character: Character
        var count: Int
        let originalCount: Int
        let canOpen: Bool
        let canClose: Bool

        init(character: Character, count: Int, canOpen: Bool, canClose: Bool) {
            self.character = character
            self.count = count
            self.originalCount = count
            self.canOpen = canOpen
            self.canClose = canClose
        }
    }

    /// A `[` or `![` a link or an image may begin at
    private final class Bracket {
        let isImage: Bool
        /// Where its text begins in the source
        let start: Int
        var isActive = true

        init(isImage: Bool, start: Int) {
            self.isImage = isImage
            self.start = start
        }
    }

    private enum Node {
        case inline(Inline)
        case delimiter(Delimiter)
        case bracket(Bracket)
    }

    /// The inlines of a paragraph, a heading or a cell
    func inlines(_ source: String) -> [Inline] {
        let characters = Array(source)
        var nodes = [Node]()
        var text = ""

        func flushText() {
            guard !text.isEmpty else { return }
            nodes.append(.inline(.text(text)))
            text = ""
        }

        var index = 0
        while index < characters.count {
            let character = characters[index]
            switch character {
            case "\\":
                // A line break, or a character that means nothing more
                if index + 1 < characters.count, characters[index + 1] == "\n" {
                    flushText()
                    nodes.append(.inline(.lineBreak))
                    index += 2
                    while index < characters.count, characters[index] == " " { index += 1 }
                }
                else if index + 1 < characters.count, Self.isASCIIPunctuation(characters[index + 1]) {
                    text.append(characters[index + 1])
                    index += 2
                }
                else {
                    text.append(character)
                    index += 1
                }

            case "`":
                // Code, as far as a run of as many backticks
                let count = Self.run(of: "`", in: characters, at: index)
                if let close = Self.closingBackticks(characters, from: index + count, count: count) {
                    var code = String(characters[(index + count) ..< close]).map { $0 == "\n" ? " " : $0 }
                    if code.count >= 2, code.first == " ", code.last == " ", !code.allSatisfy({ $0 == " " }) {
                        code = Array(code.dropFirst().dropLast())
                    }
                    flushText()
                    nodes.append(.inline(.code(String(code))))
                    index = close + count
                }
                else {
                    text += String(repeating: "`", count: count)
                    index += count
                }

            case "*", "_", "~":
                let count = Self.run(of: character, in: characters, at: index)
                if character == "~", count > 2 {
                    text += String(repeating: "~", count: count)
                    index += count
                    break
                }
                let before: Character? = index > 0 ? characters[index - 1] : nil
                let after: Character? = index + count < characters.count ? characters[index + count] : nil
                let isBeforeSpace = before?.isWhitespace ?? true
                let isAfterSpace = after?.isWhitespace ?? true
                let isBeforePunctuation = Self.isPunctuation(before)
                let isAfterPunctuation = Self.isPunctuation(after)
                let isLeftFlanking = !isAfterSpace && (!isAfterPunctuation || isBeforeSpace || isBeforePunctuation)
                let isRightFlanking = !isBeforeSpace && (!isBeforePunctuation || isAfterSpace || isAfterPunctuation)
                let canOpen = character == "_" ? isLeftFlanking && (!isRightFlanking || isBeforePunctuation) : isLeftFlanking
                let canClose = character == "_" ? isRightFlanking && (!isLeftFlanking || isAfterPunctuation) : isRightFlanking
                flushText()
                nodes.append(.delimiter(Delimiter(character: character, count: count, canOpen: canOpen, canClose: canClose)))
                index += count

            case "!" where index + 1 < characters.count && characters[index + 1] == "[":
                flushText()
                nodes.append(.bracket(Bracket(isImage: true, start: index + 2)))
                index += 2

            case "[":
                flushText()
                nodes.append(.bracket(Bracket(isImage: false, start: index + 1)))
                index += 1

            case "]":
                flushText()
                index = closeBracket(at: index, in: characters, nodes: &nodes)

            case "<":
                // A link written as it leads
                if let (destination, end) = Self.autolink(characters, at: index) {
                    flushText()
                    let shown = destination.hasPrefix("mailto:") && !String(characters[(index + 1) ..< (end - 1)]).hasPrefix("mailto:")
                        ? String(destination.dropFirst("mailto:".count)) : destination
                    nodes.append(.inline(.link(destination: destination, [.text(shown)])))
                    index = end
                }
                else {
                    text.append(character)
                    index += 1
                }

            case "&":
                if let (entity, end) = Self.entity(characters, at: index) {
                    text += entity
                    index = end
                }
                else {
                    text.append(character)
                    index += 1
                }

            case "\n":
                // Two spaces before the end of the line break it
                var spaces = 0
                while text.last == " " {
                    text.removeLast()
                    spaces += 1
                }
                flushText()
                nodes.append(.inline(spaces >= 2 ? .lineBreak : .softBreak))
                index += 1
                while index < characters.count, characters[index] == " " { index += 1 }

            default:
                text.append(character)
                index += 1
            }
        }
        flushText()
        return Self.resolvingEmphasis(nodes)
    }

    /// Closes the bracket opened last at a `]`, making a link or an image of
    /// it where one follows, and says where the source goes on
    private func closeBracket(at index: Int, in characters: [Character], nodes: inout [Node]) -> Int {
        guard let opening = nodes.lastIndex(where: { if case .bracket = $0 { return true }; return false }),
              case .bracket(let bracket) = nodes[opening]
        else {
            nodes.append(.inline(.text("]")))
            return index + 1
        }

        func literal() -> Int {
            nodes[opening] = .inline(.text(bracket.isImage ? "![" : "["))
            nodes.append(.inline(.text("]")))
            return index + 1
        }
        guard bracket.isActive else { return literal() }

        // Where it leads: written after it, or named by a reference
        var destination: String?
        var end = index + 1
        if index + 1 < characters.count, characters[index + 1] == "(",
           let (written, after) = Self.inlineLinkTail(characters, from: index + 1) {
            destination = written
            end = after
        }
        else {
            let label = String(characters[bracket.start ..< index])
            if index + 1 < characters.count, characters[index + 1] == "[",
               let close = characters[(index + 2)...].firstIndex(of: "]") {
                let named = String(characters[(index + 2) ..< close])
                if let found = references[Self.normalizedLabel(named.isEmpty ? label : named)] {
                    destination = found
                    end = close + 1
                }
            }
            if destination == nil, let found = references[Self.normalizedLabel(label)] {
                destination = found
            }
        }
        guard let destination = destination else { return literal() }

        // The link, of what is between the brackets
        let content = Self.resolvingEmphasis(Array(nodes[(opening + 1)...]))
        nodes.removeSubrange(opening...)
        nodes.append(.inline(bracket.isImage ? .image(content) : .link(destination: destination, content)))

        // No link is set in another
        if !bracket.isImage {
            for node in nodes {
                if case .bracket(let earlier) = node, !earlier.isImage { earlier.isActive = false }
            }
        }
        return end
    }

    /// Pairs the runs of `*`, `_` and `~` that open emphasis with those that
    /// close it, as CommonMark does, and leaves the rest as text
    private static func resolvingEmphasis(_ list: [Node]) -> [Inline] {
        var nodes = list
        var openersBottom = [String: Int]()
        var closerIndex = 0
        while closerIndex < nodes.count {
            guard case .delimiter(let closer) = nodes[closerIndex], closer.canClose, closer.count > 0 else {
                closerIndex += 1
                continue
            }

            // The nearest opener it may close
            let key = "\(closer.character)\(closer.canOpen)\(closer.originalCount % 3)"
            let bottom = openersBottom[key] ?? -1
            var openerIndex: Int?
            var index = closerIndex - 1
            while index > bottom {
                if case .delimiter(let opener) = nodes[index], opener.character == closer.character, opener.canOpen, opener.count > 0 {
                    if closer.character == "~" {
                        if opener.count == closer.count {
                            openerIndex = index
                            break
                        }
                    }
                    else {
                        let isOddMatch = (opener.canClose || closer.canOpen)
                            && (opener.originalCount + closer.originalCount) % 3 == 0
                            && !(opener.originalCount % 3 == 0 && closer.originalCount % 3 == 0)
                        if !isOddMatch {
                            openerIndex = index
                            break
                        }
                    }
                }
                index -= 1
            }

            // None: it may still open emphasis later on
            guard let found = openerIndex, case .delimiter(let opener) = nodes[found] else {
                openersBottom[key] = closerIndex - 1
                if !closer.canOpen {
                    nodes[closerIndex] = .inline(.text(String(repeating: closer.character, count: closer.count)))
                }
                closerIndex += 1
                continue
            }

            // The emphasis, of what is between them
            let used = closer.character == "~" ? closer.count : (opener.count >= 2 && closer.count >= 2 ? 2 : 1)
            let content = inlines(of: nodes[(found + 1) ..< closerIndex])
            let emphasis: Inline = closer.character == "~" ? .strikethrough(content) : used == 2 ? .strong(content) : .emphasis(content)
            opener.count -= used
            closer.count -= used
            nodes.replaceSubrange((found + 1) ..< closerIndex, with: [.inline(emphasis)])
            closerIndex = found + 2
            if opener.count == 0 {
                nodes.remove(at: found)
                closerIndex -= 1
            }
            if closer.count == 0 {
                nodes.remove(at: closerIndex)
            }
        }
        return inlines(of: nodes[...])
    }

    /// The inlines of nodes, those left unpaired as the text they are
    /// written in, and the text that comes together made one
    private static func inlines(of nodes: ArraySlice<Node>) -> [Inline] {
        var result = [Inline]()
        for node in nodes {
            let inline: Inline
            switch node {
            case .inline(let value): inline = value
            case .delimiter(let delimiter):
                guard delimiter.count > 0 else { continue }
                inline = .text(String(repeating: delimiter.character, count: delimiter.count))
            case .bracket(let bracket): inline = .text(bracket.isImage ? "![" : "[")
            }
            if case .text(let text) = inline, case .text(let previous)? = result.last {
                result[result.count - 1] = .text(previous + text)
            }
            else {
                result.append(inline)
            }
        }
        return result
    }

    //--------------------------------------------------------------//
    // MARK: - Pieces of inlines
    //--------------------------------------------------------------//

    private static func run(of character: Character, in characters: [Character], at index: Int) -> Int {
        var count = 0
        while index + count < characters.count, characters[index + count] == character { count += 1 }
        return count
    }

    private static func closingBackticks(_ characters: [Character], from start: Int, count: Int) -> Int? {
        var index = start
        while index < characters.count {
            if characters[index] == "`" {
                let length = run(of: "`", in: characters, at: index)
                if length == count { return index }
                index += length
            }
            else {
                index += 1
            }
        }
        return nil
    }

    /// What follows the brackets of a link: `(destination "title")`, and
    /// where the source goes on after it
    private static func inlineLinkTail(_ characters: [Character], from open: Int) -> (String, Int)? {
        var index = open + 1
        func skipSpaces() {
            while index < characters.count, characters[index].isWhitespace { index += 1 }
        }
        skipSpaces()
        guard index < characters.count else { return nil }

        // Its destination, which may be left out
        var destination = ""
        if characters[index] != ")" {
            guard let (written, end) = linkDestination(characters, from: index) else { return nil }
            destination = written
            index = end
        }
        skipSpaces()

        // Its title
        if index < characters.count, let close = ([Character("\""): Character("\""), "'": "'", "(": ")"] as [Character: Character])[characters[index]] {
            index += 1
            while index < characters.count, characters[index] != close {
                if characters[index] == "\\" { index += 1 }
                index += 1
            }
            guard index < characters.count else { return nil }
            index += 1
            skipSpaces()
        }
        guard index < characters.count, characters[index] == ")" else { return nil }
        return (destination, index + 1)
    }

    /// Where a link leads, in `<…>` or as far as a space, and where the source
    /// goes on after it
    private static func linkDestination(_ characters: [Character], from start: Int) -> (String, Int)? {
        var index = start
        var destination = ""
        if characters[index] == "<" {
            index += 1
            while index < characters.count, characters[index] != ">" {
                guard characters[index] != "<", characters[index] != "\n" else { return nil }
                if characters[index] == "\\", index + 1 < characters.count, isASCIIPunctuation(characters[index + 1]) { index += 1 }
                destination.append(characters[index])
                index += 1
            }
            guard index < characters.count else { return nil }
            return (destination, index + 1)
        }

        var depth = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace || character.asciiValue.map({ $0 < 0x20 }) == true { break }
            if character == "\\", index + 1 < characters.count, isASCIIPunctuation(characters[index + 1]) {
                destination.append(characters[index + 1])
                index += 2
                continue
            }
            if character == "(" { depth += 1 }
            if character == ")" {
                if depth == 0 { break }
                depth -= 1
            }
            destination.append(character)
            index += 1
        }
        guard depth == 0, !destination.isEmpty else { return nil }
        return (destination, index)
    }

    /// A link written in `<…>`: an address or an email address
    private static func autolink(_ characters: [Character], at start: Int) -> (String, Int)? {
        guard let close = characters[(start + 1)...].firstIndex(of: ">") else { return nil }
        let content = String(characters[(start + 1) ..< close])
        guard !content.isEmpty, !content.contains(where: { $0.isWhitespace || $0 == "<" }) else { return nil }

        // An address: a scheme, a colon, and the rest
        if let colon = content.firstIndex(of: ":") {
            let scheme = content[..<colon]
            if (2 ... 32).contains(scheme.count), scheme.first?.isLetter == true,
               scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "." || $0 == "-") }) {
                return (content, close + 1)
            }
        }

        // An email address
        let parts = content.split(separator: "@", omittingEmptySubsequences: false)
        if parts.count == 2, !parts[0].isEmpty, parts[1].contains("."),
           content.allSatisfy({ $0.isASCII && !$0.isWhitespace }) {
            return ("mailto:" + content, close + 1)
        }
        return nil
    }

    /// The character an entity such as `&amp;` stands for
    private static func entity(_ characters: [Character], at start: Int) -> (String, Int)? {
        guard let end = characters[start...].prefix(40).firstIndex(of: ";") else { return nil }
        let name = String(characters[(start + 1) ..< end])
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            }
            else {
                value = UInt32(digits)
            }
            guard let code = value else { return nil }
            let scalar = Unicode.Scalar(code == 0 ? 0xFFFD : code) ?? Unicode.Scalar(0xFFFD)!
            return (String(Character(scalar)), end + 1)
        }
        let named: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
            "copy": "©", "reg": "®", "trade": "™", "hellip": "…", "mdash": "—", "ndash": "–",
            "laquo": "«", "raquo": "»", "yen": "¥", "times": "×", "divide": "÷", "middot": "·",
        ]
        guard let value = named[name] else { return nil }
        return (value, end + 1)
    }

    private static func isASCIIPunctuation(_ character: Character) -> Bool {
        guard let value = character.asciiValue else { return false }
        return (0x21 ... 0x2F).contains(value) || (0x3A ... 0x40).contains(value)
            || (0x5B ... 0x60).contains(value) || (0x7B ... 0x7E).contains(value)
    }

    /// Punctuation and symbols, by which emphasis is let open or close
    private static func isPunctuation(_ character: Character?) -> Bool {
        guard let scalar = character?.unicodeScalars.first else { return false }
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation,
             .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            return true
        default:
            return false
        }
    }
}

private extension String {
    /// The text with every line ended by `\n`
    func replacingLineEnds() -> String {
        guard contains("\r") else { return self }
        var result = ""
        result.reserveCapacity(utf8.count)
        // "\r\n" is one Character in Swift
        for character in self {
            result.append(character == "\r\n" || character == "\r" ? "\n" : character)
        }
        return result
    }

    func trimmingTrailingSpaces() -> String {
        var result = self
        while let last = result.last, last == " " || last == "\t" { result.removeLast() }
        return result
    }

    func trimmingSpaces() -> String {
        String(trimmingTrailingSpaces().drop { $0 == " " || $0 == "\t" })
    }
}
