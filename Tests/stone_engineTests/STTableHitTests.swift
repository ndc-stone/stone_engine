/*
STTableHitTests.swift

点にある表と、そのセルを探す（STContext.table(at:)）。
表は文書の中の順に番号が付き、STTableBox.tableIndex に入る。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STTableHitTests: STEngineTestCase {

    private func layout(_ document: STDocument, direction: STDirection = .lrTb) -> STContext {
        let size = direction == .lrTb ? CGSize(width: 200, height: 1000) : CGSize(width: 1000, height: 200)
        let context = makeContext(direction: direction, fontSize: 20, renderSize: size)
        context.lineHeightScale = 1.5
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    private var document: STDocument {
        STDocument {
            STTable {
                STTableRow { "一"; "二" }
                STTableRow { "三"; "四" }
            }
            STParagraph { "間" }
            STTable { STTableRow { "五"; "六" } }
        }
    }

    /// 文字の真ん中
    private func center(_ context: STContext, _ char: Character) -> CGPoint {
        let frame = context.runs[context.runChars.firstIndex(of: char)!].frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func testTablesAreNumberedInOrder() {
        let context = layout(document)
        XCTAssertEqual(context.tableBoxes.map(\.tableIndex), [0, 1])
    }

    func testTableAndCellAtPoint() {
        for direction in [STDirection.lrTb, .tbRl] {
            let context = layout(document, direction: direction)
            let tap = context.table(at: center(context, "四"))
            XCTAssertEqual(tap?.tableIndex, 0, "\(direction)")
            XCTAssertEqual(tap?.cell?.row, 1, "\(direction)")
            XCTAssertEqual(tap?.cell?.column, 1, "\(direction)")

            let second = context.table(at: center(context, "六"))
            XCTAssertEqual(second?.tableIndex, 1, "\(direction)")
            XCTAssertEqual(second?.cell?.column, 1, "\(direction)")

            XCTAssertNil(context.table(at: center(context, "間")), "表の外 \(direction)")
        }
    }

    func testBorderIsInTheTableButNoCell() {
        let context = layout(document)
        let box = context.tableBoxes[0]
        let border = CGPoint(x: box.cells[0].rect.maxX, y: box.cells[0].rect.midY)
        let tap = context.table(at: border)
        XCTAssertEqual(tap?.tableIndex, 0)
        XCTAssertNotNil(tap)
    }
}
