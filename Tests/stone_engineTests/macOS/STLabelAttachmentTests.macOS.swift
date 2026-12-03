/*
STLabelAttachmentTests.swift

ラベルが添付の画像を描き、ビューを置くことを検証する。
*/

#if os(macOS)
import XCTest
@testable import stone_engine

@MainActor
final class STLabelAttachmentTests: STLabelRenderTestCase {

    private func redImage() -> CGImage {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    private func makeLabel(_ document: STDocument) -> STLabel {
        let label = STLabel(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        label.fontSize = 20
        label.document = document
        label.parseAndLayout()
        return label
    }

    func testImageIsDrawn() throws {
        let label = makeLabel(STDocument {
            STParagraph { "前"; STInline.attachment(.image(redImage(), size: CGSize(width: 20, height: 20))); "後" }
        })
        let rep = try render(label)
        let rect = label.context.rect(of: label.context.attachments[0])
        let scale = CGFloat(rep.pixelsWide) / label.bounds.width
        let color = rep.colorAt(x: Int(rect.midX * scale), y: Int(rect.midY * scale))?.usingColorSpace(.sRGB)
        // 色空間の変換で多少ずれる
        XCTAssertGreaterThan(color?.redComponent ?? 0, 0.9)
        XCTAssertLessThan(color?.greenComponent ?? 1, 0.3)
        XCTAssertLessThan(color?.blueComponent ?? 1, 0.3)
    }

    func testRenderSample() throws {
        guard let directory = ProcessInfo.processInfo.environment["STYLE_RENDER_OUTPUT"] else { return }
        for direction in [STDirection.lrTb, .tbRl] {
            let label = STLabel(frame: direction == .lrTb ? CGRect(x: 0, y: 0, width: 300, height: 80) : CGRect(x: 0, y: 0, width: 80, height: 300))
            label.fontSize = 20
            label.lineHeightScale = 1.6
            label.direction = direction
            label.document = STDocument {
                STParagraph {
                    "画像"
                    STInline.attachment(.image(redImage(), size: CGSize(width: 16, height: 16)))
                    "と横長"
                    STInline.attachment(.image(redImage(), size: CGSize(width: 40, height: 8)))
                    "とベースx"
                    STInline.attachment(.image(redImage(), size: CGSize(width: 8, height: 8), alignment: .baseline))
                    "の後"
                }
            }
            label.parseAndLayout()
            let rep = try render(label)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("attachments-\(direction).png"))
        }
    }

    func testViewIsPlacedAndRemoved() {
        let label = makeLabel(STDocument {
            STParagraph { "前"; STInline.attachment(.view("box", size: CGSize(width: 30, height: 12))); "後" }
        })
        var asked = [STAttachment]()
        label.attachmentViewProvider = { asked.append($0); return NSView() }
        label.layout()

        XCTAssertEqual(asked.count, 1)
        let view = label.subviews.first
        XCTAssertEqual(view?.frame, label.context.rect(of: label.context.attachments[0]))

        // 同じビューを使い続ける
        label.layout()
        XCTAssertEqual(asked.count, 1)
        XCTAssertTrue(label.subviews.first === view)

        // 文書から消えれば外す
        label.document = STDocument(text: "なし")
        label.layout()
        XCTAssertTrue(label.subviews.isEmpty)
    }
}
#endif
