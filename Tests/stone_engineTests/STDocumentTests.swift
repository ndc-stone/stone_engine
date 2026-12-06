/*
STDocumentTests.swift

文書（STDocument）を run と表に落とす段を検証する。

文書は木だが、レイアウトが読むのは平らな run と、その横に並ぶ表（ルビ、
スタイル、リンク）だけ。ここで確かめるのは、
- 地の文だけの文書が、元の文字列と同じ run になること（=これまでの経路と同じ組版）
- スタイルが入れ子の内側優先で重なり、run ごとの ID になること
- リンクが内側優先の、重ならない範囲になること
- Markdown が日本語組版の言葉に置き換わること
*/

import XCTest
@testable import stone_engine

@MainActor
final class STDocumentTests: STEngineTestCase {

    //--------------------------------------------------------------//
    // MARK: - Helper
    //--------------------------------------------------------------//

    private func parse(document: STDocument, into context: STContext? = nil) -> STContext {
        let context = context ?? makeContext()
        STParser(context: context).parse(document: document)
        return context
    }

    /// run ごとのスタイル
    private func runStyles(_ context: STContext) -> [STStyle] {
        context.runs.map { context.styles[$0.styleId] }
    }

    /// リンクごとの「文字列／行き先」
    private func linkTexts(_ context: STContext) -> [(text: String, link: STLink)] {
        context.links.map { (String(context.runChars[$0.runIdRange]), $0.link) }
    }

    private func rubyPairs(_ context: STContext) -> [(base: String, reading: String)] {
        context.rubies.map {
            (String(context.runChars[$0.rbcRunIdRange]), String(context.runChars[$0.rtcRunIdRange]))
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Plain text
    //--------------------------------------------------------------//

    func testPlainDocumentIsSameTextAsString() {
        let text = "吾輩は猫である。\n名前はまだ無い。\n\nどこで生れたか。"
        let document = STDocument(text: text)

        XCTAssertEqual(document.plainText, text)

        let context = parse(document: document)
        XCTAssertEqual(runText(context), text)
        XCTAssertEqual(context.styles, [.plain])
        XCTAssertTrue(context.runs.allSatisfy { $0.styleId == 0 })
        XCTAssertTrue(context.links.isEmpty)
        XCTAssertTrue(context.rubies.isEmpty)
    }

    func testPlainDocumentLaysOutAsString() {
        let text = "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。\n何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。"

        for direction in [STDirection.lrTb, .tbRl] {
            let byText = makeContext(direction: direction, renderSize: CGSize(width: 200, height: 200))
            STParser(context: byText).parse(text: text)
            STLayout(context: byText).layout()

            let byDocument = makeContext(direction: direction, renderSize: CGSize(width: 200, height: 200))
            STParser(context: byDocument).parse(document: STDocument(text: text))
            STLayout(context: byDocument).layout()

            XCTAssertEqual(byText.runChars, byDocument.runChars)
            for (a, b) in zip(byText.runs, byDocument.runs) {
                XCTAssertEqual(a.line, b.line)
                XCTAssertEqual(a.frame, b.frame)
            }
            XCTAssertEqual(byText.renderedSize, byDocument.renderedSize)
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Style
    //--------------------------------------------------------------//

    func testNestedStylesCascade() {
        let red = STColor.red
        let document = STDocument {
            STParagraph {
                "あ"
                STInline.span(.bold) {
                    "い"
                    STInline.span(.color(red)) { "う" }
                    STInline.span(STStyle(isBold: false)) { "え" }
                }
                "お"
            }
        }
        let context = parse(document: document)

        XCTAssertEqual(runText(context), "あいうえお")
        let styles = runStyles(context)
        XCTAssertEqual(styles[0], .plain)
        XCTAssertEqual(styles[1], .bold)
        XCTAssertEqual(styles[2], STStyle(color: red, isBold: true))
        XCTAssertEqual(styles[3], STStyle(isBold: false))
        XCTAssertEqual(styles[4], .plain)

        // 同じスタイルは同じ ID
        XCTAssertEqual(context.runs[0].styleId, context.runs[4].styleId)
        XCTAssertEqual(context.styles.count, 4)
    }

    func testStyleApplying() {
        let style = STStyle.bold.applying(.superscript).applying(STStyle(isBold: false))
        XCTAssertEqual(style.isBold, false)
        XCTAssertEqual(style.verticalPosition, .superscript)
        XCTAssertTrue(STStyle.plain.isPlain)
        XCTAssertFalse(style.isPlain)
    }

    //--------------------------------------------------------------//
    // MARK: - Link
    //--------------------------------------------------------------//

    func testLinksInnermostWins() {
        let outer = STLink("outer")
        let inner = STLink("inner")
        let document = STDocument {
            STParagraph {
                "前"
                STInline.link(outer) {
                    "外"
                    STInline.link(inner) { "内" }
                    "外"
                }
                "後"
            }
        }
        let context = parse(document: document)

        let links = linkTexts(context)
        XCTAssertEqual(links.map(\.text), ["外", "内", "外"])
        XCTAssertEqual(links.map(\.link), [outer, inner, outer])
    }

    func testLinkSpansStylesAndURL() {
        let url = URL(string: "https://example.com")!
        let document = STDocument {
            STParagraph {
                STInline.link(url) {
                    "リン"
                    STInline.span(.bold) { "ク" }
                }
            }
        }
        let context = parse(document: document)

        XCTAssertEqual(linkTexts(context).map(\.text), ["リンク"])
        XCTAssertEqual(context.links.first?.link.url, url)
    }

    //--------------------------------------------------------------//
    // MARK: - Ruby
    //--------------------------------------------------------------//

    func testRubyInDocument() {
        let document = STDocument {
            STParagraph {
                "今日は"
                STInline.ruby("晴天", reading: "せいてん")
                "なり"
                STInline.ruby("空", reading: "")
            }
        }
        let context = makeContext()
        context.rubyFontScale = 0.5
        parse(document: document, into: context)

        XCTAssertEqual(runText(context), "今日は晴天せいてんなり空")
        let pairs = rubyPairs(context)
        XCTAssertEqual(pairs.map(\.base), ["晴天"])
        XCTAssertEqual(pairs.map(\.reading), ["せいてん"])
        XCTAssertEqual(context.runs[5].fontScale, 0.5)
        XCTAssertEqual(context.runs[3].fontScale, 1)

        XCTAssertEqual(STContext.revealCharacterCount(of: document), "今日は晴天なり空".count)
    }

    func testRevealCountOfParagraphs() {
        let document = STDocument {
            "あいう"
            "えお"
        }
        XCTAssertEqual(STContext.revealCharacterCount(of: document), "あいう\nえお".count)
    }

    //--------------------------------------------------------------//
    // MARK: - Builder
    //--------------------------------------------------------------//

    func testBuilderControlFlow() {
        let flag = true
        let items = ["a", "b"]
        let paragraph = STParagraph {
            if flag { "x" } else { "y" }
            for item in items { item }
            STInline.lineBreak
        }
        XCTAssertEqual(paragraph.plainText, "xab\n")
    }

    // Markdown is read by Foundation's AttributedString, and the label is
    // a view: both are Apple's only
    #if os(iOS) || os(macOS)

    //--------------------------------------------------------------//
    // MARK: - Markdown
    //--------------------------------------------------------------//

    private func markdown(_ text: String, parser: STMarkdownParser = STMarkdownParser()) -> STContext {
        parse(document: parser.document(from: text))
    }

    func testMarkdownEmphasis() {
        let context = markdown("普通**太字**と*強調*と~~取消~~")

        XCTAssertEqual(runText(context), "普通太字と強調と取消")
        let styles = runStyles(context)
        XCTAssertEqual(styles[0], .plain)
        XCTAssertEqual(styles[2], .bold)
        XCTAssertEqual(styles[5], .emphasis(.sesame))
        XCTAssertEqual(styles[8].lineDecoration, .strikethrough)
    }

    func testMarkdownLink() {
        let context = markdown("前[リン**ク**](https://example.com)後")

        XCTAssertEqual(runText(context), "前リンク後")
        XCTAssertEqual(linkTexts(context).map(\.text), ["リンク"])
        XCTAssertEqual(context.links.first?.link.url, URL(string: "https://example.com"))
    }

    func testMarkdownParagraphsAndSoftBreaks() {
        let context = markdown("吾輩は\n猫である。\n\nHello\nworld")
        XCTAssertEqual(runText(context), "吾輩は猫である。\nHello world")
    }

    func testMarkdownHardBreak() {
        let context = markdown("一行目  \n二行目")
        XCTAssertEqual(runText(context), "一行目\n二行目")
    }

    func testMarkdownHeadingAndLists() {
        let context = markdown("# 見出し\n\n- りんご\n- みかん\n\n1. 一\n2. 二")

        XCTAssertEqual(runText(context), "見出し\n・りんご\n・みかん\n1. 一\n2. 二")
        XCTAssertEqual(runStyles(context)[0], .bold)
    }

    func testMarkdownTable() {
        let context = markdown("| 語 | 読み |\n|---|---|\n| 猫 | ねこ |")
        XCTAssertEqual(runText(context), "語\n読み\n猫\nねこ")
    }

    func testMarkdownRubyNotation() {
        let parser = STMarkdownParser(rubyNotation: .aozora)
        // CommonMark では、約物（》）の直後に文字が続く ** は閉じにならない。
        // 強調を後ろに置いて確かめる
        let context = markdown("空は**晴天《せいてん》**", parser: parser)

        XCTAssertEqual(runText(context), "空は晴天せいてん")
        XCTAssertEqual(rubyPairs(context).map(\.base), ["晴天"])
        XCTAssertEqual(runStyles(context)[2], .bold)
    }

    func testMarkdownParserEquality() {
        XCTAssertTrue(STMarkdownParser().isEqual(to: STMarkdownParser()))
        XCTAssertFalse(STMarkdownParser().isEqual(to: STMarkdownParser(rubyNotation: .aozora)))
    }

    //--------------------------------------------------------------//
    // MARK: - Label
    //--------------------------------------------------------------//

    func testLabelReadsTextWithParser() {
        let label = STLabel(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        label.textParser = STMarkdownParser()
        label.text = "**太字**です"
        let size = label.sizeThatFits(CGSize(width: 300, height: 300))
        XCTAssertGreaterThan(size.width, 0)

        let context = STContext()
        context.fontManager.refresh()
        label.parseContent(into: context)
        XCTAssertEqual(runText(context), "太字です")
        XCTAssertEqual(context.styles[context.runs[0].styleId], .bold)

        // 文書が与えられれば、それが優先する
        label.document = STDocument(text: "文書")
        label.parseContent(into: context)
        XCTAssertEqual(runText(context), "文書")
    }

    #endif // os(iOS) || os(macOS)
}
