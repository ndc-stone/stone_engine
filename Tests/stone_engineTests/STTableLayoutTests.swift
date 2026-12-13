/*
STTableLayoutTests.swift

表（STTable）を検証する。

行は行の重なる方向に、セルは行の進む方向に並ぶ（縦組みでは行が右から左へ、
セルが上から下へ）。セルの中は普通の段落として組み、表の行は最も高いセルの
行数だけ取る。行の高さは行送りの倍数なので、隣り合うセルの行も、表の後の
文も、行送りの格子に乗ったままになる。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STTableLayoutTests: STEngineTestCase {

    private let fontSize: CGFloat = 20
    private var pitch: CGFloat { fontSize * 1.5 }
    private var gap: CGFloat { pitch - fontSize }

    private func layout(_ document: STDocument, direction: STDirection = .lrTb, configure: ((STContext) -> Void)? = nil) -> STContext {
        let size = direction == .lrTb ? CGSize(width: 200, height: 1000) : CGSize(width: 1000, height: 200)
        let context = makeContext(direction: direction, fontSize: fontSize, renderSize: size)
        context.lineHeightScale = 1.5
        configure?(context)
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    /// 文字の run（文字列で探す）
    private func run(_ context: STContext, _ char: Character) -> STRun {
        let index = context.runChars.firstIndex(of: char)!
        return context.runs[index]
    }

    private var grid: STTable {
        STTable {
            STTableRow { "一"; "二" }
            STTableRow { "三"; "四" }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Across
    //--------------------------------------------------------------//

    func testCellsSideBySideAndRowsOnTheGrid() {
        let context = layout(STDocument {
            STParagraph { "前" }
            grid
            STParagraph { "後" }
        })
        let top = run(context, "前").frame.minY

        // 列の幅は、1 字と左右の余白 0.5 em ずつ
        XCTAssertEqual(run(context, "一").frame.minX, 10, accuracy: 0.01)
        XCTAssertEqual(run(context, "二").frame.minX, 50, accuracy: 0.01)
        XCTAssertEqual(run(context, "三").frame.minX, 10, accuracy: 0.01)
        XCTAssertEqual(run(context, "一").frame.minY - top, pitch, accuracy: 0.01)
        XCTAssertEqual(run(context, "二").frame.minY - top, pitch, accuracy: 0.01, "同じ行のセルは同じ高さ")
        XCTAssertEqual(run(context, "四").frame.minY - top, pitch * 2, accuracy: 0.01)
        XCTAssertEqual(run(context, "後").frame.minY - top, pitch * 3, accuracy: 0.01)

        // 表の枠は行間の半分ずつ外に出る
        let table = context.tableBoxes[0]
        XCTAssertEqual(table.rowCount, 2)
        XCTAssertEqual(table.columnCount, 2)
        XCTAssertEqual(table.rect.minX, 0, accuracy: 0.01)
        XCTAssertEqual(table.rect.width, 80, accuracy: 0.01)
        XCTAssertEqual(table.rect.minY, top + pitch - gap * 0.5, accuracy: 0.01)
        XCTAssertEqual(table.rect.height, pitch * 2, accuracy: 0.01)
        XCTAssertEqual(table.cells.map(\.rect.minX), [0, 40, 0, 40])
        XCTAssertEqual(context.renderedSize.height, pitch * 4, accuracy: 0.5)
    }

    func testRowTakesItsTallestCell() {
        let context = layout(STDocument {
            STTable(style: STTableStyle(columns: [STTableColumn(width: .fixed(3))])) {
                STTableRow { "一二三四五六"; "あ" }
                STTableRow { "下"; "い" }
            }
            STParagraph { "後" }
        })
        let top = run(context, "一").frame.minY

        // 3 em の列に余白を除いて 2 字ずつ、3 行
        XCTAssertEqual(run(context, "五").frame.minY - top, pitch * 2, accuracy: 0.01)
        XCTAssertEqual(run(context, "あ").frame.minY - top, 0, accuracy: 0.01)
        XCTAssertEqual(run(context, "下").frame.minY - top, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(run(context, "い").frame.minY - top, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(run(context, "後").frame.minY - top, pitch * 4, accuracy: 0.01)
        XCTAssertEqual(context.tableBoxes[0].cells[2].rect.minY - context.tableBoxes[0].rect.minY, pitch * 3, accuracy: 0.01)
    }

    func testTableEndingInAShortCellEndsPastTheTallest() {
        let context = layout(STDocument {
            STTable(style: STTableStyle(columns: [STTableColumn(width: .fixed(3))])) {
                STTableRow { "一二三四五六"; "あ" }
            }
        })
        XCTAssertEqual(context.renderedSize.height, pitch * 3, accuracy: 0.5)
    }

    func testSpans() {
        let context = layout(STDocument {
            STTable {
                STTableRow {
                    STTableCell("縦", rowSpan: 2)
                    "右"
                }
                STTableRow { "下" }
                STTableRow {
                    STTableCell("横", columnSpan: 2)
                }
            }
        })
        let cells = context.tableBoxes[0].cells
        XCTAssertEqual(cells.map(\.row), [0, 0, 1, 2])
        XCTAssertEqual(cells.map(\.column), [0, 1, 1, 0])
        XCTAssertEqual(run(context, "下").frame.minX, run(context, "右").frame.minX, accuracy: 0.01, "縦に結合したセルの横に入る")
        XCTAssertEqual(cells[0].rect.height, pitch * 2, accuracy: 0.01)
        XCTAssertEqual(cells[3].rect.width, context.tableBoxes[0].rect.width, accuracy: 0.01)
    }

    func testAutoColumnsShareTheRoom() {
        let long = String(repeating: "吾輩は猫である。", count: 4)
        let context = layout(STDocument {
            STTable {
                STTableRow { "短い"; long }
            }
        })
        let table = context.tableBoxes[0]
        XCTAssertLessThanOrEqual(table.rect.width, 200.01)
        XCTAssertEqual(table.cells[0].rect.width, fontSize * 3, accuracy: 0.01, "短い列は中身の幅のまま")
        let lastRun = context.runs[context.runs.count - 1]
        XCTAssertLessThanOrEqual(lastRun.frame.maxX, 200.01)
    }

    func testFillsWidthAndFraction() {
        let filled = layout(STDocument {
            STTable(style: STTableStyle(fillsWidth: true)) { STTableRow { "一"; "二" } }
        })
        XCTAssertEqual(filled.tableBoxes[0].rect.width, 200, accuracy: 0.01)
        XCTAssertEqual(filled.tableBoxes[0].cells[0].rect.width, 100, accuracy: 0.01)

        let fraction = layout(STDocument {
            STTable(style: STTableStyle(columns: [STTableColumn(width: .fraction(0.75))])) { STTableRow { "一"; "二" } }
        })
        XCTAssertEqual(fraction.tableBoxes[0].cells[0].rect.width, 150, accuracy: 0.01)
    }

    func testColumnAsLongAsItsTextKeepsItOnOneLine() {
        // 列の幅は中身の長さちょうど。字の幅を足していく誤差で、最後の字が
        // 次の行に送られない
        let context = makeContext(direction: .lrTb, fontSize: 14.7, renderSize: CGSize(width: 455.7, height: 1000))
        context.lineHeightScale = 1.5
        STParser(context: context).parse(document: STDocument {
            STTable {
                STTableRow { "ma"; "mya"; "（ja）" }
                STTableRow { "a"; "b"; "c" }
            }
        })
        STLayout(context: context).layout()
        for text in ["ma", "mya", "（ja）"] {
            let start = context.runChars.firstIndex(of: text.first!)!
            let runs = context.runs[start ..< start + text.count]
            XCTAssertEqual(Set(runs.map(\.line)).count, 1, "\(text) は 1 行に入る")
        }
    }

    func testMinimumColumnLength() {
        // 長い列が狭い幅に収まらないときは、幅に収まるように縮む（3 字と余白）
        let row = STTableRow { "一二三四五六"; "一二三四五六"; "七" }
        let squeezed = layout(STDocument { STTable { row } })
        XCTAssertEqual(squeezed.tableBoxes[0].cells[0].rect.width, fontSize * 4, accuracy: 0.01)
        XCTAssertEqual(squeezed.tableBoxes[0].rect.width, 200, accuracy: 0.01)

        // 最低の長さがあれば、その長さより縮まない。表は幅をはみ出す
        let kept = layout(STDocument {
            STTable(style: STTableStyle(minimumColumnLength: 4)) { row }
        })
        let cells = kept.tableBoxes[0].cells
        XCTAssertEqual(cells[0].rect.width, fontSize * 5, accuracy: 0.01)
        XCTAssertEqual(cells[1].rect.width, fontSize * 5, accuracy: 0.01)
        XCTAssertEqual(cells[2].rect.width, fontSize * 2, accuracy: 0.01, "それより短い列は中身の幅のまま")
        XCTAssertEqual(kept.tableBoxes[0].rect.width, fontSize * 12, accuracy: 0.01)
        XCTAssertGreaterThan(kept.tableBoxes[0].rect.width, 200)
        XCTAssertEqual(run(kept, "四").frame.minY, run(kept, "一").frame.minY, accuracy: 0.01, "4 字は 1 行に入る")
        XCTAssertGreaterThan(run(kept, "五").frame.minY, run(kept, "一").frame.minY, "5 字目から次の行")
    }

    func testColumnAlignment() {
        let context = layout(STDocument {
            STTable(style: STTableStyle(columns: [STTableColumn(width: .fixed(5), textAlign: .center)])) {
                STTableRow { "中" }
            }
        })
        XCTAssertEqual(run(context, "中").frame.midX, 50, accuracy: 0.01)
    }

    func testTableInBox() {
        let context = layout(STDocument {
            STContainer(style: .quotation) { grid }
        })
        XCTAssertEqual(context.tableBoxes[0].rect.minX, fontSize * 1.5, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(context.blockBoxes[0].rect.maxY, context.tableBoxes[0].rect.maxY - 0.01)
    }

    func testTableBeginsPastFigures() {
        let context = layout(STDocument {
            STFloat(.view("figure", size: CGSize(width: 60, height: 70)))
            STParagraph { "横" }
            grid
        })
        XCTAssertEqual(run(context, "一").frame.minY - run(context, "横").frame.minY, pitch * 3, accuracy: 0.01)
        XCTAssertEqual(run(context, "一").frame.minX, 10, accuracy: 0.01)
    }

    //--------------------------------------------------------------//
    // MARK: - Down
    //--------------------------------------------------------------//

    func testTableDown() {
        let context = layout(STDocument {
            STParagraph { "前" }
            grid
        }, direction: .tbRl)
        // セルは上から下へ、行は右から左へ
        XCTAssertEqual(run(context, "一").frame.minY, 10, accuracy: 0.01)
        XCTAssertEqual(run(context, "二").frame.minY, 50, accuracy: 0.01)
        XCTAssertEqual(run(context, "一").frame.minX, run(context, "二").frame.minX, accuracy: 0.01)
        XCTAssertEqual(run(context, "前").frame.minX - run(context, "一").frame.minX, pitch, accuracy: 0.01)
        XCTAssertEqual(run(context, "一").frame.minX - run(context, "三").frame.minX, pitch, accuracy: 0.01)

        let table = context.tableBoxes[0]
        XCTAssertEqual(table.rect.minY, 0, accuracy: 0.01)
        XCTAssertEqual(table.rect.height, 80, accuracy: 0.01)
        XCTAssertEqual(table.rect.maxX, run(context, "一").frame.maxX + gap * 0.5, accuracy: 0.01)
        XCTAssertEqual(table.rect.width, pitch * 2, accuracy: 0.01)
    }

    //--------------------------------------------------------------//
    // MARK: - Text
    //--------------------------------------------------------------//

    func testTableText() {
        let document = STDocument { grid }
        XCTAssertEqual(document.plainText, "一\t二\n三\t四")
        let context = layout(document)
        XCTAssertEqual(runText(context), "一\n二\n三\n四")
        XCTAssertEqual(STContext.revealCharacterCount(of: document), 7)
        XCTAssertTrue(context.hasRunsOutOfLineOrder)
    }

    func testEmptyCells() {
        let context = layout(STDocument {
            STTable {
                STTableRow { STTableCell(blocks: []); "二" }
                STTableRow { "三"; STTableCell(blocks: []) }
            }
            STParagraph { "後" }
        })
        XCTAssertEqual(context.tableBoxes[0].cells.count, 4)
        XCTAssertEqual(run(context, "後").frame.minY - run(context, "二").frame.minY, pitch * 2, accuracy: 0.01)
    }

    func testMarkdownTable() {
        let document = STMarkdownParser().document(from: "| 語 | 読み |\n|---|:---:|\n| 猫 | ねこ |\n| 犬 | |")
        guard case .table(let table) = document.blocks.first else { return XCTFail("\(document.blocks)") }
        XCTAssertEqual(table.headerRowCount, 1)
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertEqual(table.rows.map { $0.cells.count }, [2, 2, 2])
        XCTAssertEqual(table.style.columns.map(\.textAlign), [nil, .center])
        XCTAssertEqual(table.rows[2].cells[1].blocks, [])

        let context = layout(document)
        XCTAssertEqual(context.styles[run(context, "語").styleId], .bold, "見出しの行は太字")
        XCTAssertEqual(context.styles[run(context, "猫").styleId], .plain)
    }
}
