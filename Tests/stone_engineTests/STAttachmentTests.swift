/*
STAttachmentTests.swift

行の中に置く画像・ビュー（STAttachment）のレイアウトを検証する。

添付は 1 文字として run になり、行の方向にはその長さだけ場所を取る。
フレームは行の em ボックスのままで、描く矩形はその中に中央揃え
（横書きでベースライン揃えも可）。縦書きでは回転させず立てて置く。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STAttachmentTests: STEngineTestCase {

    private func layout(_ document: STDocument, direction: STDirection = .lrTb, renderSize: CGSize = CGSize(width: 400, height: 400)) -> STContext {
        let context = makeContext(direction: direction, fontSize: 20, renderSize: renderSize)
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    private func document(_ attachment: STAttachment) -> STDocument {
        STDocument { STParagraph { "前"; STInline.attachment(attachment); "後" } }
    }

    func testFlattenedAsOneCharacter() {
        let attachment = STAttachment.view("icon", size: CGSize(width: 30, height: 10))
        let document = self.document(attachment)
        XCTAssertEqual(document.plainText, "前\u{FFFC}後")
        XCTAssertEqual(STContext.revealCharacterCount(of: document), 3)

        let context = layout(document)
        XCTAssertEqual(context.attachments, [STAttachmentRun(runId: 1, attachment: attachment)])
        XCTAssertTrue(context.runs[1].flags.contains(.attachment))
        XCTAssertEqual(context.runs[1].glyph, 0)
    }

    func testLayoutAcross() {
        let attachment = STAttachment.view("icon", size: CGSize(width: 30, height: 10))
        let context = layout(document(attachment))
        let runs = context.runs

        XCTAssertEqual(runs[1].frame.width, 30)
        XCTAssertEqual(runs[2].frame.minX, runs[1].frame.maxX, accuracy: 0.01)
        XCTAssertEqual(runs[1].frame.height, runs[0].frame.height, accuracy: 0.5, "フレームは行の em ボックス")

        let rect = context.rect(of: context.attachments[0])
        XCTAssertEqual(rect.size, CGSize(width: 30, height: 10))
        XCTAssertEqual(rect.midY, runs[1].frame.midY, accuracy: 0.01)
    }

    func testBaselineAlignment() {
        let attachment = STAttachment.view("icon", size: CGSize(width: 10, height: 10), alignment: .baseline)
        let context = layout(document(attachment))
        let rect = context.rect(of: context.attachments[0])
        XCTAssertEqual(rect.maxY, context.runs[0].position.y, accuracy: 0.01)
    }

    func testLayoutDown() {
        let attachment = STAttachment.view("icon", size: CGSize(width: 10, height: 30))
        let context = layout(document(attachment), direction: .tbRl)
        let runs = context.runs

        XCTAssertFalse(context.isClockwise(run: runs[1]))
        XCTAssertEqual(runs[1].frame.height, 30)
        XCTAssertEqual(runs[2].frame.minY, runs[1].frame.maxY, accuracy: 0.01)

        let rect = context.rect(of: context.attachments[0])
        XCTAssertEqual(rect.size, CGSize(width: 10, height: 30))
        XCTAssertEqual(rect.midX, runs[0].frame.midX, accuracy: 0.01)
    }

    func testLineBreaksAroundTallAttachmentDown() {
        // 1 列 100pt に、2 字（40pt）のあとの 80pt の添付は入らない
        let attachment = STAttachment.view("icon", size: CGSize(width: 10, height: 80))
        let context = layout(STDocument { STParagraph { "一二"; STInline.attachment(attachment) } },
                             direction: .tbRl, renderSize: CGSize(width: 400, height: 100))
        XCTAssertEqual(context.runs[2].line, 1)
    }

    func testHiddenAttachmentIsNotShown() {
        let attachment = STAttachment.view("icon", size: CGSize(width: 10, height: 10))
        let context = makeContext(fontSize: 20, renderSize: CGSize(width: 60, height: 400))
        context.maxLineCount = 1
        STParser(context: context).parse(document: STDocument { STParagraph { "一二三四"; STInline.attachment(attachment) } })
        STLayout(context: context).layout()
        XCTAssertTrue(context.shownAttachments().isEmpty)
    }
}
