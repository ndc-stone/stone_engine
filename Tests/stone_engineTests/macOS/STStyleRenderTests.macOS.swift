/*
STStyleRenderTests.swift

スタイルが描画に出ることを、オフスクリーンで描いて確かめる。

色・太字は字の塗りに、背景・線・圏点は字の脇に描かれる。レイアウトは
動かさないので、ここで見るのは「描かれたかどうか」と「どこに描かれたか」。
STYLE_RENDER_OUTPUT を設定すると、描いた画像を書き出す（目視用）。
*/

#if os(macOS)
import XCTest
@testable import stone_engine

@MainActor
final class STStyleRenderTests: STLabelRenderTestCase {

    private func makeStyledLabel(_ document: STDocument, direction: STDirection = .lrTb) -> STLabel {
        let size = direction == .lrTb ? CGSize(width: 480, height: 160) : CGSize(width: 200, height: 480)
        let label = STLabel(frame: CGRect(origin: .zero, size: size))
        label.fontSize = 30
        label.lineHeightScale = 1.8
        label.direction = direction
        label.document = document
        label.parseAndLayout()
        return label
    }

    private func write(_ rep: NSBitmapImageRep, name: String) {
        guard let directory = ProcessInfo.processInfo.environment["STYLE_RENDER_OUTPUT"] else { return }
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// 一つの絵の中の、色が (r, g, b) に近い画素の数
    private func count(_ rep: NSBitmapImageRep, r: CGFloat, g: CGFloat, b: CGFloat) -> Int {
        var count = 0
        for y in 0 ..< rep.pixelsHigh {
            for x in 0 ..< rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.9 else { continue }
                if abs(c.redComponent - r) < 0.15, abs(c.greenComponent - g) < 0.15, abs(c.blueComponent - b) < 0.15 { count += 1 }
            }
        }
        return count
    }

    private var sample: STDocument {
        STDocument {
            STParagraph {
                "普通"
                STInline.span(.bold) { "太字" }
                STInline.span(.color(.red)) { "赤" }
                STInline.span(STStyle(backgroundColor: .yellow)) { "背景" }
                STInline.span(STStyle(lineDecoration: .underline)) { "下線" }
            }
            STParagraph {
                STInline.span(STStyle(lineDecoration: .strikethrough)) { "取消" }
                STInline.span(.emphasis(.sesame)) { "強調" }
                STInline.span(.emphasis(.dot)) { "点" }
                STInline.span(.emphasis(.circle)) { "丸" }
                "H"
                STInline.span(.subscript) { "2" }
                "O x"
                STInline.span(.superscript) { "2" }
                STInline.span(.emphasis(.sesame)) { STInline.ruby("晴天", reading: "せいてん") }
            }
        }
    }

    func testStylesAreDrawn() throws {
        for direction in [STDirection.lrTb, .tbRl] {
            let label = makeStyledLabel(sample, direction: direction)
            let rep = try render(label)
            write(rep, name: "styles-\(direction)")

            XCTAssertGreaterThan(count(rep, r: 1, g: 0, b: 0), 10, "赤い字が描かれていない \(direction)")
            XCTAssertGreaterThan(count(rep, r: 1, g: 1, b: 0), 100, "背景が描かれていない \(direction)")
        }
    }

    func testBoldIsHeavier() throws {
        let plain = try render(makeStyledLabel(STDocument { STParagraph { "永永永" } }))
        let bold = try render(makeStyledLabel(STDocument { STParagraph { STInline.span(.bold) { "永永永" } } }))
        XCTAssertGreaterThan(inkRatio(bold), inkRatio(plain) * 1.1)
    }

    func testDecorationsLeaveGlyphsWhereTheyWere() throws {
        // 下線は字の下に足されるだけで、字そのものは動かない
        let plain = makeStyledLabel(STDocument { STParagraph { "下線" } })
        let lined = makeStyledLabel(STDocument { STParagraph { STInline.span(STStyle(lineDecoration: .underline)) { "下線" } } })
        XCTAssertEqual(plain.context.runs.map(\.position), lined.context.runs.map(\.position))
        XCTAssertGreaterThan(inkRatio(try render(lined)), inkRatio(try render(plain)))
    }
}
#endif
