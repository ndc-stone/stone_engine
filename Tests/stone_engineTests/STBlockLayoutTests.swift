/*
STBlockLayoutTests.swift

ブロックのレイアウトを検証する：段落のスタイル（字下げ・揃え・前後の空き）、
箱（引用など）、行をまたぐ添付。

行の方向の空きは行単位（行取り）なので、どの行も行送りの倍数の位置に来る。
前後の空きは隣どうしで大きいほうだけが残り、文書の先頭と末尾の空きは捨てる。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STBlockLayoutTests: STEngineTestCase {

    private let fontSize: CGFloat = 20

    private func layout(_ document: STDocument, direction: STDirection = .lrTb, width: CGFloat = 200, configure: ((STContext) -> Void)? = nil) -> STContext {
        let size = direction == .lrTb ? CGSize(width: width, height: 1000) : CGSize(width: 1000, height: width)
        let context = makeContext(direction: direction, fontSize: fontSize, renderSize: size)
        context.lineHeightScale = 1.5
        configure?(context)
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    private var pitch: CGFloat { fontSize * 1.5 }

    /// 行ごとの最初の run
    private func firstRuns(_ context: STContext) -> [STRun] {
        lineRanges(context).map { context.runs[$0.lowerBound] }
    }

    //--------------------------------------------------------------//
    // MARK: - Paragraph
    //--------------------------------------------------------------//

    func testFirstLineIndent() {
        let context = layout(STDocument {
            STParagraph(style: .indented) {
                "一二三四五六七八九十一二三"
                STInline.lineBreak
                "改行後"
            }
        })
        let lines = firstRuns(context)
        XCTAssertEqual(lines[0].frame.minX, fontSize, accuracy: 0.01, "一行目は一字下げ")
        XCTAssertEqual(lines[1].frame.minX, 0, accuracy: 0.01, "折り返しは下げない")
        XCTAssertEqual(lines[2].frame.minX, 0, accuracy: 0.01, "段落内の改行の後も下げない")
    }

    func testHangingIndentAndEndIndent() {
        let context = layout(STDocument {
            STParagraph(style: STParagraphStyle(firstLineIndent: -1, startIndent: 1, endIndent: 2)) {
                "・一二三四五六七八九十一二三四五六七八九十"
            }
        })
        let lines = firstRuns(context)
        XCTAssertEqual(lines[0].frame.minX, 0, accuracy: 0.01)
        XCTAssertEqual(lines[1].frame.minX, fontSize, accuracy: 0.01)
        for range in lineRanges(context) {
            let maxX = range.map { context.runs[$0].frame.maxX }.max() ?? 0
            XCTAssertLessThanOrEqual(maxX, 200 - fontSize * 2 + 0.01, "行末の字下げを越えない")
        }
    }

    func testTextAlignPerParagraph() {
        let context = layout(STDocument {
            STParagraph(style: STParagraphStyle(textAlign: .center)) { "中" }
            STParagraph(style: STParagraphStyle(textAlign: .trailng)) { "末" }
            STParagraph { "頭" }
        })
        let lines = firstRuns(context)
        XCTAssertEqual(lines[0].frame.midX, 100, accuracy: 0.01)
        XCTAssertEqual(lines[1].frame.maxX, 200, accuracy: 0.01)
        XCTAssertEqual(lines[2].frame.minX, 0, accuracy: 0.01)
    }

    func testSpacesCollapseAndAreDroppedAtEnds() {
        let context = layout(STDocument {
            STParagraph(style: STParagraphStyle(spaceBefore: 3, spaceAfter: 1)) { "一" }
            STParagraph(style: STParagraphStyle(spaceBefore: 2, spaceAfter: 4)) { "二" }
        })
        let lines = firstRuns(context)
        XCTAssertEqual(lines[0].frame.minY, 0, accuracy: 0.01, "先頭の空きは捨てる")
        XCTAssertEqual(lines[1].frame.minY - lines[0].frame.minY, pitch * 3, accuracy: 0.01, "大きいほうの 2 行だけ空く")
        XCTAssertEqual(context.lineBoxes[1].blockStart, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(context.renderedSize.height, pitch * 4, accuracy: 0.5, "末尾の空きは捨てる")
    }

    func testSpaceDown() {
        let context = layout(STDocument {
            STParagraph { "一" }
            STParagraph(style: STParagraphStyle(spaceBefore: 1)) { "二" }
        }, direction: .tbRl)
        let lines = firstRuns(context)
        XCTAssertEqual(lines[0].frame.minX - lines[1].frame.minX, pitch * 2, accuracy: 0.01)
    }

    //--------------------------------------------------------------//
    // MARK: - Box
    //--------------------------------------------------------------//

    private var boxed: STDocument {
        STDocument {
            STParagraph { "前" }
            STContainer(style: STBoxStyle(startMargin: 1, endMargin: 1, startPadding: 1, spaceBefore: 1, paddingBefore: 1, paddingAfter: 1,
                                          backgroundColor: .yellow)) {
                STParagraph { "中" }
            }
            STParagraph { "後" }
        }
    }

    func testBoxAcross() {
        let context = layout(boxed)
        let lines = firstRuns(context)
        let gap = pitch - fontSize

        // 前の後に 1 行空き、箱の中に 1 行の余白、その後に「中」
        XCTAssertEqual(lines[1].frame.minY - lines[0].frame.minY, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(lines[1].frame.minX, fontSize * 2, accuracy: 0.01, "箱の外の余白と内の余白だけ下がる")
        XCTAssertEqual(lines[2].frame.minY - lines[1].frame.minY, pitch * 2, accuracy: 0.01, "箱の後の余白 1 行")

        XCTAssertEqual(context.blockBoxes.count, 1)
        let box = context.blockBoxes[0].rect
        XCTAssertEqual(box.minX, fontSize, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 200 - fontSize, accuracy: 0.01)
        XCTAssertEqual(box.minY, lines[1].frame.minY - pitch - gap * 0.5, accuracy: 0.5)
        XCTAssertEqual(box.maxY, lines[1].frame.maxY + pitch + gap * 0.5, accuracy: 0.5)
        XCTAssertEqual(context.blockBoxes[0].lineRange, 1 ..< 2)
    }

    func testBoxDown() {
        let context = layout(boxed, direction: .tbRl)
        let lines = firstRuns(context)
        let gap = pitch - fontSize
        let box = context.blockBoxes[0].rect
        XCTAssertEqual(box.minY, fontSize, accuracy: 0.01)
        XCTAssertEqual(box.maxX, lines[1].frame.maxX + pitch + gap * 0.5, accuracy: 0.5)
        XCTAssertEqual(box.minX, lines[1].frame.minX - pitch - gap * 0.5, accuracy: 0.5)
    }

    func testBoxCutAtMaxLineCount() {
        let context = layout(STDocument {
            STParagraph { "前" }
            STContainer(style: STBoxStyle(backgroundColor: .yellow)) {
                STParagraph { "一" }
                STParagraph { "二" }
            }
        }) { $0.maxLineCount = 2 }
        let box = context.blockBoxes[0].rect
        XCTAssertEqual(box.height, pitch, accuracy: 0.5, "表示される 1 行分だけ")

        let hidden = layout(STDocument {
            STParagraph { "前" }
            STContainer(style: STBoxStyle(backgroundColor: .yellow)) { STParagraph { "一" } }
        }) { $0.maxLineCount = 1 }
        XCTAssertTrue(hidden.blockBoxes.isEmpty)
    }

    func testBoxWithoutDrawingIsNotOutput() {
        let context = layout(STDocument { STContainer(style: STBoxStyle(startPadding: 1)) { STParagraph { "中" } } })
        XCTAssertTrue(context.blockBoxes.isEmpty)
        XCTAssertEqual(firstRuns(context)[0].frame.minX, fontSize, accuracy: 0.01)
    }

    //--------------------------------------------------------------//
    // MARK: - Block attachment
    //--------------------------------------------------------------//

    func testBlockAttachmentTakesLines() {
        // 高さ 70 は、em 20 と行送り 30 で 1 + 2 行
        let attachment = STAttachment.view("figure", size: CGSize(width: 100, height: 70))
        let context = layout(STDocument {
            STParagraph { "前" }
            attachment
            STParagraph { "後" }
        })
        let lines = firstRuns(context)
        XCTAssertTrue(lines[1].flags.contains(.blockAttachment))
        XCTAssertEqual(lines[1].frame.width, 200, accuracy: 0.01, "行の幅いっぱい")
        XCTAssertEqual(lines[2].frame.minY - lines[1].frame.minY, pitch * 3, accuracy: 0.01)

        let rect = context.rect(of: context.attachments[0])
        XCTAssertEqual(rect.midX, 100, accuracy: 0.01)
        let extent = pitch * 2 + fontSize
        XCTAssertEqual(rect.midY, lines[1].frame.minY + extent * 0.5, accuracy: 0.01)
    }

    func testTrailingBlockAttachmentCountsInRenderedSize() {
        let attachment = STAttachment.view("figure", size: CGSize(width: 100, height: 70))
        let context = layout(STDocument { STParagraph { "前" }; attachment })
        XCTAssertEqual(context.renderedSize.height, pitch * 4, accuracy: 0.5)
    }

    func testBlockAttachmentDown() {
        let attachment = STAttachment.view("figure", size: CGSize(width: 70, height: 100))
        let context = layout(STDocument {
            STParagraph { "前" }
            attachment
            STParagraph { "後" }
        }, direction: .tbRl)
        let lines = firstRuns(context)
        XCTAssertEqual(lines[1].frame.minX - lines[2].frame.minX, pitch * 3, accuracy: 0.01)
        let rect = context.rect(of: context.attachments[0])
        XCTAssertEqual(rect.midY, 100, accuracy: 0.01)
        XCTAssertEqual(rect.maxX, lines[1].frame.maxX - (pitch * 2 + fontSize - 70) * 0.5, accuracy: 0.01)
    }

    // Markdown is read by Foundation's AttributedString, on Apple's platforms only
    #if os(iOS) || os(macOS)

    //--------------------------------------------------------------//
    // MARK: - Markdown
    //--------------------------------------------------------------//

    func testMarkdownBlocks() {
        let document = STMarkdownParser().document(from: "> 引用\n> 二行目\n\n- 項目\n  - 入れ子\n\n```\ncode\n```")
        guard document.blocks.count == 4 else { return XCTFail("\(document.blocks)") }

        guard case .container(let quote) = document.blocks[0] else { return XCTFail() }
        XCTAssertEqual(quote.style, .quotation)

        guard case .paragraph(let item) = document.blocks[1], case .paragraph(let nested) = document.blocks[2] else { return XCTFail() }
        XCTAssertEqual(item.style, STParagraphStyle(firstLineIndent: -1, startIndent: 1))
        XCTAssertEqual(nested.style, STParagraphStyle(firstLineIndent: -1, startIndent: 2))

        guard case .container(let code) = document.blocks[3] else { return XCTFail() }
        XCTAssertEqual(code.blocks.map(\.plainText), ["code"])
    }

    #endif // os(iOS) || os(macOS)
}
