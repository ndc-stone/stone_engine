/*
STStyleLayoutTests.swift

スタイルのうち、レイアウトに効くもの（大きさ、上付き・下付き）と、
レイアウトの上に描くもの（背景、線、圏点）の置き場所を検証する。

フレームは行の em ボックスのまま変えず、字の位置（position）だけを動かす。
脇に描くものはフレームから決まるので、字の大きさに左右されない。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STStyleLayoutTests: STEngineTestCase {

    private func layout(_ document: STDocument, direction: STDirection = .lrTb) -> STContext {
        let context = makeContext(direction: direction, fontSize: 20, renderSize: CGSize(width: 400, height: 400))
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    //--------------------------------------------------------------//
    // MARK: - Size
    //--------------------------------------------------------------//

    func testEffectiveFontScale() {
        XCTAssertEqual(STStyle.plain.effectiveFontScale, 1)
        XCTAssertEqual(STStyle(fontScale: 2).effectiveFontScale, 1, "1 より大きくはしない")
        XCTAssertEqual(STStyle(fontScale: 0.5).effectiveFontScale, 0.5)
        XCTAssertEqual(STStyle.superscript.effectiveFontScale, STStyle.scriptFontScale)
        XCTAssertEqual(STStyle(fontScale: 0.5, verticalPosition: .subscript).effectiveFontScale, 0.5 * STStyle.scriptFontScale, accuracy: 0.0001)
    }

    func testSmallerTextTakesLessOfTheLine() {
        for direction in [STDirection.lrTb, .tbRl] {
            let context = layout(STDocument {
                STParagraph {
                    "あ"
                    STInline.span(STStyle(fontScale: 0.5)) { "い" }
                    "う"
                }
            }, direction: direction)
            let runs = context.runs
            XCTAssertEqual(runs[1].fontScale, 0.5)

            let isVertical = direction == .tbRl
            let length = { (r: STRun) in isVertical ? r.frame.height : r.frame.width }
            XCTAssertEqual(length(runs[1]), length(runs[0]) * 0.5, accuracy: 0.5, "\(direction)")

            // 次の字は、小さい字の分だけ詰まる
            let start = { (r: STRun) in isVertical ? r.frame.minY : r.frame.minX }
            XCTAssertEqual(start(runs[2]) - start(runs[1]), length(runs[1]), accuracy: 0.01, "\(direction)")

            // フレームの行方向の幅は行の em ボックスのまま
            let cross = { (r: STRun) in isVertical ? r.frame.width : r.frame.height }
            XCTAssertEqual(cross(runs[1]), cross(runs[0]), accuracy: 0.01, "\(direction)")
        }
    }

    func testSmallerTextIsCentredGoingDown() {
        let context = layout(STDocument {
            STParagraph { "あ"; STInline.span(STStyle(fontScale: 0.5)) { "い" } }
        }, direction: .tbRl)
        let runs = context.runs
        XCTAssertEqual(runs[1].position.x - runs[0].position.x, 20 * 0.25, accuracy: 0.01)
    }

    func testSuperscriptAndSubscriptAcross() {
        let context = layout(STDocument {
            STParagraph {
                "x"
                STInline.span(.superscript) { "2" }
                STInline.span(.subscript) { "2" }
            }
        })
        let runs = context.runs
        XCTAssertEqual(runs[1].position.y, runs[0].position.y - 20 * 0.35, accuracy: 0.01)
        XCTAssertEqual(runs[2].position.y, runs[0].position.y + 20 * 0.15, accuracy: 0.01)
        XCTAssertEqual(runs[1].frame.minY, runs[0].frame.minY, accuracy: 0.01, "フレームは動かさない")
    }

    func testSuperscriptAndSubscriptDown() {
        let context = layout(STDocument {
            STParagraph {
                "注"
                STInline.span(.superscript) { "一" }
                STInline.span(.subscript) { "二" }
            }
        }, direction: .tbRl)
        let runs = context.runs
        let room = 20 * (1 - STStyle.scriptFontScale)
        XCTAssertEqual(runs[1].position.x - runs[0].position.x, room, accuracy: 0.01, "上付きは右へ")
        XCTAssertEqual(runs[2].position.x - runs[0].position.x, 0, accuracy: 0.01, "下付きは左へ")
    }

    //--------------------------------------------------------------//
    // MARK: - Decoration
    //--------------------------------------------------------------//

    func testNoDecorationsForPlainText() {
        let context = layout(STDocument { STParagraph { STInline.span(.bold) { "太字" } } })
        XCTAssertTrue(STDecorations(context: context).isEmpty)
    }

    func testDecorationPlacesAcross() {
        let context = layout(STDocument {
            STParagraph {
                STInline.span(STStyle(backgroundColor: .yellow)) { "背" }
                STInline.span(STStyle(lineDecoration: .underline)) { "下" }
                STInline.span(STStyle(lineDecoration: .strikethrough)) { "取" }
                STInline.span(.emphasis()) { "強、" }
            }
        })
        let runs = context.runs
        let decorations = STDecorations(context: context)

        XCTAssertEqual(decorations.backgrounds.map(\.rect), [runs[0].frame])

        XCTAssertEqual(decorations.lines.count, 2)
        let underline = decorations.lines[0].rect
        XCTAssertEqual(underline.maxY, runs[1].frame.maxY, accuracy: 0.01)
        XCTAssertEqual(underline.minX, runs[1].frame.minX)
        let strike = decorations.lines[1].rect
        XCTAssertEqual(strike.midY, runs[2].frame.midY, accuracy: 0.01)

        // 圏点は字の上、句読点には付けない
        XCTAssertEqual(decorations.marks.map(\.runId), [3])
        XCTAssertLessThan(decorations.marks[0].rect.maxY, runs[3].frame.minY)
        XCTAssertEqual(decorations.marks[0].rect.midX, runs[3].frame.midX, accuracy: 0.01)
    }

    func testDecorationPlacesDown() {
        let context = layout(STDocument {
            STParagraph {
                STInline.span(STStyle(lineDecoration: .underline)) { "下" }
                STInline.span(.emphasis()) { "強" }
            }
        }, direction: .tbRl)
        let runs = context.runs
        let decorations = STDecorations(context: context)

        // 傍線と圏点は右に
        XCTAssertEqual(decorations.lines[0].rect.maxX, runs[0].frame.maxX, accuracy: 0.01)
        XCTAssertGreaterThan(decorations.marks[0].rect.minX, runs[1].frame.maxX)
    }

    func testEmphasisMarkGoesOutsideReading() {
        let context = layout(STDocument {
            STParagraph { STInline.span(.emphasis()) { STInline.ruby("晴", reading: "せい") } }
        })
        let decorations = STDecorations(context: context)
        let reading = context.runs[1].frame
        XCTAssertEqual(decorations.marks.map(\.runId), [0], "読みには付けない")
        XCTAssertLessThan(decorations.marks[0].rect.maxY, reading.minY)
    }

    func testFlattenedFontScales() {
        let flat = STDocumentFlattener.flatten(STDocument {
            STParagraph {
                "あ"
                STInline.span(STStyle(fontScale: 0.5)) { STInline.ruby("晴", reading: "せ") }
            }
        }, readingFontScale: 0.5)
        XCTAssertEqual(flat.fontScales, [1, 0.5, 0.25])

        let plain = STDocumentFlattener.flatten(STDocument { STParagraph { STInline.span(.bold) { "あ" } } }, readingFontScale: 0.5)
        XCTAssertTrue(plain.fontScales.isEmpty)
    }
}
