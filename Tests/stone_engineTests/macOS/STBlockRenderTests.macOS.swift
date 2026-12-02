/*
STBlockRenderTests.swift

段落のスタイル、ブロックの箱、ブロックの添付を描いて確かめる。
STYLE_RENDER_OUTPUT を設定すると、描いた画像を書き出す（目視用）。
*/

#if os(macOS)
import XCTest
@testable import stone_engine

@MainActor
final class STBlockRenderTests: STLabelRenderTestCase {

    static func blueImage() -> CGImage {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    static var sample: STDocument {
        STDocument {
            STParagraph(style: .indented) { "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。" }
            STContainer(style: STBoxStyle(startMargin: 1, startPadding: 1, spaceBefore: 1, spaceAfter: 1,
                                          backgroundColor: .init(white: 0.92, alpha: 1), borderColor: .gray, borderWidth: 2, borderEdges: .start)) {
                STParagraph { "引用の段落。何でも薄暗いじめじめした所でニャーニャー泣いていた。" }
                STContainer(style: STBoxStyle(startMargin: 1, endMargin: 1, startPadding: 0.5, endPadding: 0.5, paddingBefore: 0,
                                              borderColor: .red, borderWidth: 1)) {
                    STParagraph(style: STParagraphStyle(textAlign: .center)) { "入れ子の箱、中央揃え" }
                }
            }
            STParagraph(style: STParagraphStyle(firstLineIndent: -1, startIndent: 1)) { "・ぶら下げ字下げの項目。二行目は一字下がって揃う。" }
            STAttachment.image(blueImage(), size: CGSize(width: 120, height: 50))
            STParagraph(style: STParagraphStyle(textAlign: .trailng)) { "末尾揃え" }
        }
    }

    static func image(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGImage {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    /// 回り込み：行頭・行末に寄せた図、箱の中の図、図を越えて始まる段落
    static var floatSample: STDocument {
        let text = "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。"
        return STDocument {
            STFloat(.image(image(red: 0.2, green: 0.4, blue: 1), size: CGSize(width: 90, height: 80)))
            STParagraph(style: .indented) { text }
            STFloat(.image(image(red: 1, green: 0.5, blue: 0.2), size: CGSize(width: 70, height: 50)), side: .end)
            STParagraph(style: .indented) { text }
            STContainer(style: STBoxStyle(startMargin: 0.5, startPadding: 1, spaceBefore: 1,
                                          backgroundColor: .init(white: 0.92, alpha: 1), borderColor: .gray, borderWidth: 2, borderEdges: .start)) {
                STFloat(.image(image(red: 0.3, green: 0.7, blue: 0.3), size: CGSize(width: 50, height: 50)))
                STParagraph { "箱の中の図。箱は図を越えて終わる。" }
            }
            STParagraph(style: STParagraphStyle(spaceBefore: 1, clear: .both)) { "図を越えて始まる段落。" }
        }
    }

    /// 表：見出しの行、結合したセル、長いセルの折り返し、箱の中の表、Markdown
    static var tableSample: STDocument {
        STDocument {
            STParagraph { "表の前の段落。" }
            STTable(
                style: STTableStyle(columns: [STTableColumn(), STTableColumn(textAlign: .center)],
                                    headerBackgroundColor: .init(white: 0.9, alpha: 1)),
                headerRowCount: 1
            ) {
                STTableRow {
                    STTableCell { STParagraph { STInline.span(.bold) { "語" } } }
                    STTableCell { STParagraph { STInline.span(.bold) { "読み" } } }
                    STTableCell { STParagraph { STInline.span(.bold) { "意味" } } }
                }
                STTableRow {
                    STTableCell("猫", rowSpan: 2)
                    "ねこ"
                    "人に飼われる小さな獣。鼠をよく捕る。"
                }
                STTableRow { "ネコ"; "片仮名の表記。" }
                STTableRow {
                    STTableCell("結合したセル", columnSpan: 3)
                }
            }
            STParagraph(style: STParagraphStyle(spaceBefore: 1)) { "表の後の段落。行送りの格子に乗る。" }
            STContainer(style: .quotation) {
                STMarkdownParser().document(from: "| 左 | 中 | 右 |\n|:--|:-:|--:|\n| あ | い | う |").blocks
            }
        }
    }

    func testRenderTableSample() throws {
        guard let directory = ProcessInfo.processInfo.environment["STYLE_RENDER_OUTPUT"] else { return }
        for direction in [STDirection.lrTb, .tbRl] {
            let label = STLabel(frame: direction == .lrTb ? CGRect(x: 0, y: 0, width: 320, height: 560) : CGRect(x: 0, y: 0, width: 640, height: 360))
            label.fontSize = 18
            label.lineHeightScale = 1.6
            label.direction = direction
            label.document = Self.tableSample
            label.parseAndLayout()
            let rep = try render(label)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("tables-\(direction).png"))
        }
    }

    func testRenderFloatSample() throws {
        guard let directory = ProcessInfo.processInfo.environment["STYLE_RENDER_OUTPUT"] else { return }
        for direction in [STDirection.lrTb, .tbRl] {
            let label = STLabel(frame: direction == .lrTb ? CGRect(x: 0, y: 0, width: 320, height: 640) : CGRect(x: 0, y: 0, width: 760, height: 320))
            label.fontSize = 18
            label.lineHeightScale = 1.6
            label.direction = direction
            label.document = Self.floatSample
            label.parseAndLayout()
            let rep = try render(label)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("floats-\(direction).png"))
        }
    }

    func testRenderSample() throws {
        guard let directory = ProcessInfo.processInfo.environment["STYLE_RENDER_OUTPUT"] else { return }
        for direction in [STDirection.lrTb, .tbRl] {
            let label = STLabel(frame: direction == .lrTb ? CGRect(x: 0, y: 0, width: 320, height: 520) : CGRect(x: 0, y: 0, width: 600, height: 320))
            label.fontSize = 18
            label.lineHeightScale = 1.6
            label.direction = direction
            label.document = Self.sample
            label.parseAndLayout()
            let rep = try render(label)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("blocks-\(direction).png"))
        }
    }
}
#endif
