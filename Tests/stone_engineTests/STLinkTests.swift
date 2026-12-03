/*
STLinkTests.swift

リンクの見た目（スタイル）と当たり判定を検証する。

リンクのスタイルは、リンクの外のスタイルの上に重なり、リンクの中に
書かれたスタイルの下になる。当たり判定は、表示されている run の
行ごとの矩形で行い、少し外れた点も近いリンクに当てる。
*/

import XCTest
@testable import stone_engine

@MainActor
final class STLinkTests: STEngineTestCase {

    private func layout(_ document: STDocument, direction: STDirection = .lrTb, width: CGFloat = 400, configure: ((STContext) -> Void)? = nil) -> STContext {
        let context = makeContext(direction: direction, fontSize: 20, renderSize: CGSize(width: width, height: 400))
        configure?(context)
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    //--------------------------------------------------------------//
    // MARK: - Style
    //--------------------------------------------------------------//

    func testLinkStyleCascade() {
        let context = layout(STDocument {
            STParagraph {
                STInline.span(.color(.red)) {
                    "赤"
                    STInline.link(STLink("a")) {
                        "青"
                        STInline.span(.bold) { "太" }
                    }
                }
            }
        }) { $0.linkStyle = STStyle(color: .blue, lineDecoration: .underline) }

        let styles = context.runs.map { context.styles[$0.styleId] }
        XCTAssertEqual(styles[0], .color(.red))
        XCTAssertEqual(styles[1], STStyle(color: .blue, lineDecoration: .underline))
        XCTAssertEqual(styles[2], STStyle(color: .blue, isBold: true, lineDecoration: .underline))
    }

    func testDefaultLinkStyleIsColored() {
        let context = layout(STDocument { STParagraph { STInline.link(STLink("a")) { "リンク" } } })
        XCTAssertNotNil(context.styles[context.runs[0].styleId].color)
    }

    //--------------------------------------------------------------//
    // MARK: - Hit test
    //--------------------------------------------------------------//

    private var twoLinks: STDocument {
        STDocument {
            STParagraph {
                "前"
                STInline.link(STLink("a")) { "リンク" }
                "の間"
                STInline.link(STLink("b")) { "次" }
            }
        }
    }

    func testRectsOfLinkOnOneLine() {
        let context = layout(twoLinks)
        let rects = context.rects(of: context.links[0])
        XCTAssertEqual(rects.count, 1)
        XCTAssertEqual(rects[0], context.runs[1].frame.union(context.runs[3].frame))
    }

    func testRectsOfLinkOverLines() {
        // 一行に 3 字しか入らないので、リンクは 2 行にまたがる
        let context = layout(twoLinks, width: 60)
        let rects = context.rects(of: context.links[0])
        XCTAssertEqual(rects.count, 2)
    }

    func testLinkAtPoint() {
        for direction in [STDirection.lrTb, .tbRl] {
            let context = layout(twoLinks, direction: direction)
            let center = { (runId: Int) in CGPoint(x: context.runs[runId].frame.midX, y: context.runs[runId].frame.midY) }

            XCTAssertEqual(context.link(at: center(2))?.link, STLink("a"), "\(direction)")
            XCTAssertEqual(context.link(at: center(6))?.link, STLink("b"), "\(direction)")
            XCTAssertNil(context.link(at: center(0)), "\(direction)")
            XCTAssertNil(context.link(at: center(5)), "\(direction)")
        }
    }

    func testLinkWithinTolerance() {
        let context = layout(twoLinks)
        let frame = context.runs[6].frame
        let below = CGPoint(x: frame.midX, y: frame.maxY + 5)

        XCTAssertNil(context.link(at: below))
        XCTAssertEqual(context.link(at: below, tolerance: 8)?.link, STLink("b"))
    }

    func testHiddenLinkIsNotHit() {
        let context = layout(twoLinks, width: 60) { $0.maxLineCount = 1 }
        let link = context.links[1]
        XCTAssertTrue(context.rects(of: link).isEmpty)
    }

    func testLinkIncludesReading() {
        let context = layout(STDocument {
            STParagraph { STInline.link(STLink("a")) { STInline.ruby("晴", reading: "せい") } }
        })
        let reading = context.runs[1].frame
        XCTAssertEqual(context.link(at: CGPoint(x: reading.midX, y: reading.midY))?.link, STLink("a"))
    }
}
