/*
STFloatLayoutTests.swift

回り込み（STFloat）を検証する。

図は行の端に寄せて置き、その横の行を短くする。図そのものは行を取らず、
後に続く段落の行にも効く。行の方向（図の高さ）は行単位で取るので、
回り込みの間も後も、どの行も行送りの格子に乗ったままになる。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STFloatLayoutTests: STEngineTestCase {

    private let fontSize: CGFloat = 20
    private var pitch: CGFloat { fontSize * 1.5 }

    private let text = String(repeating: "吾輩は猫である。名前はまだ無い。", count: 4)

    /// 幅 60・高さ 70 の図。高さ 70 は、em 20 と行送り 30 で 1 + 2 行を取る
    private func figure(_ side: STFloatSide = .start, width: CGFloat = 60, height: CGFloat = 70, id: String = "figure") -> STFloat {
        STFloat(.view(id, size: CGSize(width: width, height: height)), side: side)
    }

    private func layout(_ document: STDocument, direction: STDirection = .lrTb, configure: ((STContext) -> Void)? = nil) -> STContext {
        let size = direction == .lrTb ? CGSize(width: 200, height: 1000) : CGSize(width: 1000, height: 200)
        let context = makeContext(direction: direction, fontSize: fontSize, renderSize: size)
        context.lineHeightScale = 1.5
        configure?(context)
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    /// 行ごとの、図を除いた run
    private func textLines(_ context: STContext) -> [[STRun]] {
        var lines = [[STRun]](repeating: [], count: context.lineCount)
        for (runId, run) in context.runs.enumerated() where !context.isFloat(runId: runId) && !run.isNewline {
            lines[run.line].append(run)
        }
        return lines
    }

    private func floatFrame(_ context: STContext, _ index: Int = 0) -> CGRect {
        context.runs[context.floats[index].charIndex].frame
    }

    //--------------------------------------------------------------//
    // MARK: - Across
    //--------------------------------------------------------------//

    func testFloatAtStartShortensLinesBesideIt() {
        let context = layout(STDocument {
            figure()
            STParagraph { text }
        })
        let lines = textLines(context)
        let top = lines[0][0].frame.minY

        // 図の幅 60 と余白 1 em で、横の 3 行は 80 から始まる
        for line in 0 ..< 3 {
            XCTAssertEqual(lines[line][0].frame.minX, 80, accuracy: 0.01, "行 \(line)")
            XCTAssertLessThanOrEqual(lines[line].last!.frame.maxX, 200.01)
        }
        XCTAssertEqual(lines[3][0].frame.minX, 0, accuracy: 0.01, "図の下からは行頭に戻る")

        // 図は行を取らない：どの行も行送りの格子のまま
        for (line, runs) in lines.enumerated() {
            XCTAssertEqual(runs[0].frame.minY - top, pitch * CGFloat(line), accuracy: 0.01)
        }

        // 図は行頭に寄せ、取った 3 行（80）の中央に置く
        let frame = floatFrame(context)
        XCTAssertEqual(frame, CGRect(x: 0, y: top + 5, width: 60, height: 70))
        XCTAssertEqual(context.rect(of: context.attachments[0]), frame)
    }

    func testFloatAtEnd() {
        let context = layout(STDocument {
            figure(.end)
            STParagraph { text }
        })
        let lines = textLines(context)
        for line in 0 ..< 3 {
            XCTAssertEqual(lines[line][0].frame.minX, 0, accuracy: 0.01)
            XCTAssertLessThanOrEqual(lines[line].last!.frame.maxX, 120.01, "行 \(line) は図の手前で終わる")
        }
        XCTAssertGreaterThan(lines[3].last!.frame.maxX, 120)
        XCTAssertEqual(floatFrame(context).maxX, 200, accuracy: 0.01)
    }

    func testFloatReachesIntoTheParagraphsAfter() {
        let context = layout(STDocument {
            figure()
            STParagraph { "一行" }
            STParagraph { "次の段落" }
            STParagraph { "三つ目" }
            STParagraph { "四つ目" }
        })
        let lines = textLines(context)
        XCTAssertEqual(lines.map { $0[0].frame.minX }, [80, 80, 80, 0])
    }

    func testClearBeginsPastTheFigure() {
        let context = layout(STDocument {
            figure()
            STParagraph { "横" }
            STParagraph(style: STParagraphStyle(clear: .both)) { "下" }
        })
        let lines = textLines(context)
        XCTAssertEqual(lines[1][0].frame.minY - lines[0][0].frame.minY, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(lines[1][0].frame.minX, 0, accuracy: 0.01)

        // 反対側の図は越えない
        let other = layout(STDocument {
            figure()
            STParagraph { "横" }
            STParagraph(style: STParagraphStyle(clear: .end)) { "下" }
        })
        let otherLines = textLines(other)
        XCTAssertEqual(otherLines[1][0].frame.minY - otherLines[0][0].frame.minY, pitch, accuracy: 0.01)
    }

    func testFiguresSideBySideAndBelow() {
        let context = layout(STDocument {
            figure(id: "a")
            figure(id: "b")
            STParagraph { text }
        })
        XCTAssertEqual(floatFrame(context, 0).minX, 0, accuracy: 0.01)
        XCTAssertEqual(floatFrame(context, 1).minX, 80, accuracy: 0.01, "一つ目の余白の後に並ぶ")
        XCTAssertEqual(textLines(context)[0][0].frame.minX, 160, accuracy: 0.01)

        // 並ばなければ、一つ目の下に置く
        let below = layout(STDocument {
            figure(width: 120, id: "a")
            figure(width: 120, id: "b")
            STParagraph { text }
        })
        XCTAssertEqual(floatFrame(below, 1).minX, 0, accuracy: 0.01)
        XCTAssertEqual(floatFrame(below, 1).minY - floatFrame(below, 0).minY, pitch * 3, accuracy: 0.01)
    }

    func testLineWithNoRoomIsPassedOver() {
        let context = layout(STDocument {
            figure(width: 190)
            STParagraph { "下" }
        })
        let line = textLines(context)[0][0]
        XCTAssertEqual(line.frame.minY - floatFrame(context).minY, pitch * 3 - 5, accuracy: 0.01)
        XCTAssertEqual(line.frame.minX, 0, accuracy: 0.01)
    }

    func testTextEndsPastTheFigure() {
        let context = layout(STDocument {
            figure()
            STParagraph { "短い" }
        })
        XCTAssertEqual(context.renderedSize.height, pitch * 3, accuracy: 0.5)

        // 文書の末尾に置いた図は、最後の行から始まる
        let trailing = layout(STDocument {
            STParagraph { "前" }
            figure()
        })
        XCTAssertEqual(trailing.renderedSize.height, pitch * 4, accuracy: 0.5)
    }

    func testBoxEndsPastTheFigureInIt() {
        let context = layout(STDocument {
            STContainer(style: STBoxStyle(backgroundColor: .yellow)) {
                figure()
                STParagraph { "中" }
            }
            STParagraph { "後" }
        })
        let lines = textLines(context)
        XCTAssertEqual(lines[1][0].frame.minY - lines[0][0].frame.minY, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(lines[1][0].frame.minX, 0, accuracy: 0.01)
        let box = context.blockBoxes[0].rect
        XCTAssertGreaterThanOrEqual(box.maxY, floatFrame(context).maxY)
    }

    func testFigureInBoxIsPutInTheBox() {
        let context = layout(STDocument {
            STContainer(style: .quotation) {
                figure()
                STParagraph { text }
            }
        })
        XCTAssertEqual(floatFrame(context).minX, fontSize * 1.5, accuracy: 0.01, "箱の外と内の余白の内側")
        XCTAssertEqual(textLines(context)[0][0].frame.minX, fontSize * 1.5 + 80, accuracy: 0.01)
    }

    func testJustifiedLineBesideFigure() {
        let context = layout(STDocument {
            figure()
            STParagraph { text }
        }) { $0.textAlign = .justify }
        let lines = textLines(context)
        XCTAssertEqual(lines[0][0].frame.minX, 80, accuracy: 0.01)
        XCTAssertEqual(lines[0].last!.frame.maxX, 200, accuracy: 0.5)
    }

    //--------------------------------------------------------------//
    // MARK: - Down
    //--------------------------------------------------------------//

    func testFloatDown() {
        // 縦組みでは天に寄せる。幅 70 が行を取り、高さ 60 が行を短くする
        let context = layout(STDocument {
            STFloat(.view("figure", size: CGSize(width: 70, height: 60)))
            STParagraph { text }
        }, direction: .tbRl)
        let lines = textLines(context)
        for line in 0 ..< 3 {
            XCTAssertEqual(lines[line][0].frame.minY, 80, accuracy: 0.01, "行 \(line)")
        }
        XCTAssertEqual(lines[3][0].frame.minY, 0, accuracy: 0.01)

        let frame = floatFrame(context)
        XCTAssertEqual(frame.minY, 0, accuracy: 0.01)
        XCTAssertEqual(frame.size, CGSize(width: 70, height: 60))
        XCTAssertEqual(frame.maxX, lines[0][0].frame.maxX - 5, accuracy: 0.01, "取った 3 行の中央")
    }

    //--------------------------------------------------------------//
    // MARK: - Text
    //--------------------------------------------------------------//

    func testFigureTakesNoLineOfItsOwn() {
        let document = STDocument {
            STParagraph { "前" }
            figure()
            STParagraph { "後" }
        }
        let context = layout(document)
        XCTAssertEqual(runText(context), "前\n\u{FFFC}後")
        XCTAssertEqual(context.lineCount, 2)
        XCTAssertEqual(STContext.revealCharacterCount(of: document), 4)
    }

    func testFigureDoesNotMoveABlockAttachmentAfterIt() {
        let attachment = STAttachment.view("block", size: CGSize(width: 40, height: 20))
        let context = layout(STDocument {
            figure()
            attachment
        })
        let blockRun = context.runs[context.attachments[1].runId]
        XCTAssertTrue(blockRun.flags.contains(.blockAttachment))
        XCTAssertFalse(context.runs[context.attachments[0].runId].flags.contains(.blockAttachment))
    }

    //--------------------------------------------------------------//
    // MARK: - Box at the end
    //--------------------------------------------------------------//

    func testBoxAtTheEndHoldsItsLastLine() {
        let context = layout(STDocument {
            STParagraph { "前" }
            STContainer(style: STBoxStyle(backgroundColor: .yellow)) {
                STParagraph { "一" }
                STParagraph { "二" }
            }
        })
        let lines = textLines(context)
        let gap = pitch - fontSize
        let box = context.blockBoxes[0].rect
        XCTAssertEqual(box.minY, lines[1][0].frame.minY - gap * 0.5, accuracy: 0.5)
        XCTAssertEqual(box.maxY, lines[2][0].frame.maxY + gap * 0.5, accuracy: 0.5)
    }
}
