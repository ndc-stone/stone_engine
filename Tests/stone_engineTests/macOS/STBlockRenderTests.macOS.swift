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
