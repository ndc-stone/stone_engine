/*
STMarkdownReaderTests.swift

エンジン自身の Markdown の読み込み（STMarkdownReader）を検証する。

Apple 以外の Foundation には Markdown を読む機能がないため、エンジンが
CommonMark と GitHub の表・取り消し線を自分で読む。ここでは、ブロックと
インラインの読み方が CommonMark の決まりに沿っていることを確かめる。
*/

import XCTest
@testable import stone_engine

final class STMarkdownReaderTests: XCTestCase {
    private typealias Block = STMarkdownReader.Block
    private typealias Inline = STMarkdownReader.Inline

    private func blocks(_ text: String) -> [Block] {
        STMarkdownReader(text: text).blocks
    }

    private func inlines(_ text: String) -> [Inline] {
        let reader = STMarkdownReader(text: text)
        guard case .paragraph(let source)? = reader.blocks.first else { return [] }
        return reader.inlines(source)
    }

    //--------------------------------------------------------------//
    // MARK: - Blocks
    //--------------------------------------------------------------//

    func testHeadings() {
        XCTAssertEqual(blocks("# 一 #\n## 二\n#三\n\n見出し\n===\n小見出し\n---"), [
            .heading("一"), .heading("二"), .paragraph("#三"), .heading("見出し"), .heading("小見出し"),
        ])
    }

    func testThematicBreakAndParagraphs() {
        XCTAssertEqual(blocks("一\n二\n\n* * *\n三"), [.paragraph("一\n二"), .thematicBreak, .paragraph("三")])
    }

    func testCodeBlocks() {
        XCTAssertEqual(blocks("```swift\nlet a = 1\n\n  b\n```\n後"), [.code("let a = 1\n\n  b"), .paragraph("後")])
        XCTAssertEqual(blocks("~~~\n```\n~~~"), [.code("```")])
        XCTAssertEqual(blocks("    code\n      more\n\n文"), [.code("code\n  more"), .paragraph("文")])
        XCTAssertEqual(blocks("```\n閉じない"), [.code("閉じない")], "閉じのない囲みは文書の終わりまで")
    }

    func testQuotations() {
        XCTAssertEqual(blocks("> 一\n続き\n> > 入れ子\n\n外"), [
            .quote([.paragraph("一\n続き"), .quote([.paragraph("入れ子")])]),
            .paragraph("外"),
        ])
    }

    func testLists() {
        XCTAssertEqual(blocks("- 一\n- 二\n  続き\n    - 入れ子\n+ 別の箇条"), [
            .list(isOrdered: false, start: 1, items: [
                [.paragraph("一")],
                [.paragraph("二\n続き"), .list(isOrdered: false, start: 1, items: [[.paragraph("入れ子")]])],
            ]),
            .list(isOrdered: false, start: 1, items: [[.paragraph("別の箇条")]]),
        ])
        XCTAssertEqual(blocks("3) 三\n4) 四\n\n   段落"), [
            .list(isOrdered: true, start: 3, items: [[.paragraph("三")], [.paragraph("四"), .paragraph("段落")]]),
        ])
    }

    func testListInterruptsParagraphOnlyWhenItMay() {
        XCTAssertEqual(blocks("文\n2. 二"), [.paragraph("文\n2. 二")], "1 以外の番号は段落を切らない")
        XCTAssertEqual(blocks("文\n- 項目"), [.paragraph("文"), .list(isOrdered: false, start: 1, items: [[.paragraph("項目")]])])
    }

    func testTables() {
        XCTAssertEqual(blocks("語 | 読み\n:-- | --:\n猫 | ねこ\n`a\\|b` | |\n\n後"), [
            .table(alignments: [nil, .trailng], rows: [["語", "読み"], ["猫", "ねこ"], ["`a|b`", ""]]),
            .paragraph("後"),
        ])
        XCTAssertEqual(blocks("| 一 | 二 |\n|---|\n"), [.paragraph("| 一 | 二 |\n|---|")], "列の数が合わなければ表でない")
    }

    func testReferencesAreTakenOut() {
        let reader = STMarkdownReader(text: "[猫]: https://example.com/cat \"題\"\n\n[猫]と[犬][猫]")
        XCTAssertEqual(reader.blocks.count, 1)
        guard case .paragraph(let source) = reader.blocks[0] else { return XCTFail() }
        XCTAssertEqual(reader.inlines(source), [
            .link(destination: "https://example.com/cat", [.text("猫")]),
            .text("と"),
            .link(destination: "https://example.com/cat", [.text("犬")]),
        ])
    }

    //--------------------------------------------------------------//
    // MARK: - Inlines
    //--------------------------------------------------------------//

    func testEmphasis() {
        XCTAssertEqual(inlines("***両方***"), [.emphasis([.strong([.text("両方")])])])
        XCTAssertEqual(inlines("*a **b** c*"), [.emphasis([.text("a "), .strong([.text("b")]), .text(" c")])])
        XCTAssertEqual(inlines("**開き"), [.text("**開き")])
        XCTAssertEqual(inlines("snake_case_name"), [.text("snake_case_name")], "語の中の _ は強調にしない")
        XCTAssertEqual(inlines("* 箇条でない*"), [], "行頭の「* 」は箇条")
        XCTAssertEqual(inlines("a * b * c"), [.text("a * b * c")], "空白に挟まれた * は強調にしない")
    }

    func testStrikethrough() {
        XCTAssertEqual(inlines("~~消す~~と~一つ~"), [.strikethrough([.text("消す")]), .text("と"), .strikethrough([.text("一つ")])])
        XCTAssertEqual(inlines("前~~~三つ~~~"), [.text("前~~~三つ~~~")])
    }

    func testCodeSpans() {
        XCTAssertEqual(inlines("前`*a*`後"), [.text("前"), .code("*a*"), .text("後")])
        XCTAssertEqual(inlines("`` a`b ``"), [.code("a`b")])
        XCTAssertEqual(inlines("`閉じない"), [.text("`閉じない")])
    }

    func testLinksAndImages() {
        XCTAssertEqual(inlines("[文](https://example.com/a_(b) \"題\")"), [
            .link(destination: "https://example.com/a_(b)", [.text("文")]),
        ])
        XCTAssertEqual(inlines("![代替](画像.png)"), [.image([.text("代替")])])
        XCTAssertEqual(inlines("[外[内](b)](a)"), [.text("[外"), .link(destination: "b", [.text("内")]), .text("](a)")], "リンクの中にリンクは置かない")
        XCTAssertEqual(inlines("[ただの括弧]"), [.text("[ただの括弧]")])
        XCTAssertEqual(inlines("<https://example.com>と<a@example.com>"), [
            .link(destination: "https://example.com", [.text("https://example.com")]),
            .text("と"),
            .link(destination: "mailto:a@example.com", [.text("a@example.com")]),
        ])
    }

    func testEscapesEntitiesAndBreaks() {
        XCTAssertEqual(inlines("\\*文字\\* &amp; &#x732B; &unknown;"), [.text("*文字* & 猫 &unknown;")])
        XCTAssertEqual(inlines("一  \n二\\\n三\n四"), [
            .text("一"), .lineBreak, .text("二"), .lineBreak, .text("三"), .softBreak, .text("四"),
        ])
    }

    //--------------------------------------------------------------//
    // MARK: - Document
    //--------------------------------------------------------------//

    func testDocumentSetsListsAndCode() {
        let document = STMarkdownParser().document(from: "1. 一\n\n   続き\n2. 二\n\n```\na\nb\n```")
        XCTAssertEqual(document.blocks.map(\.plainText), ["1. 一", "続き", "2. 二", "a\nb"])
        guard case .paragraph(let second) = document.blocks[1] else { return XCTFail() }
        XCTAssertEqual(second.style, STParagraphStyle(startIndent: 0))
    }

    func testDocumentSoftBreaksBetweenScripts() {
        let document = STMarkdownParser().document(from: "**猫**\nである。\nCat\n*dog*")
        XCTAssertEqual(document.blocks.map(\.plainText), ["猫である。Cat dog"])
    }

    func testDocumentImageIsItsText() {
        let document = STMarkdownParser().document(from: "前![猫の絵](cat.png)後")
        XCTAssertEqual(document.blocks.map(\.plainText), ["前猫の絵後"])
    }
}
