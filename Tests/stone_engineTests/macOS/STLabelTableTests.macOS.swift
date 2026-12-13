/*
STLabelTableTests.swift

ラベルの上で表をクリックしたときの振る舞いを検証する。
表の中のリンクはリンクとして辿られ、それ以外の所では表が知らされる。
*/

#if os(macOS)
import XCTest
@testable import stone_engine

@MainActor
final class STLabelTableTests: XCTestCase {

    private var window: NSWindow!
    private var label: STLabel!
    private var tapped = [STTableTap]()
    private var followed = [STLink]()

    override func setUp() async throws {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        label = STLabel(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        label.fontSize = 20
        label.document = STDocument {
            STParagraph { "前" }
            STTable {
                STTableRow {
                    STTableCell { STParagraph { "一" } }
                    STTableCell { STParagraph { STInline.link(STLink("a")) { "二" } } }
                }
            }
        }
        window.contentView?.addSubview(label)
        label.parseAndLayout()
        tapped = []
        followed = []
    }

    override func tearDown() async throws {
        window.close()
        window = nil
        label = nil
    }

    private func event(_ type: NSEvent.EventType, char: Character, offset: CGFloat = 0) -> NSEvent {
        let frame = label.context.runs[label.context.runChars.firstIndex(of: char)!].frame
        let point = label.convert(CGPoint(x: frame.midX, y: frame.midY + offset), to: nil)
        return NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
    }

    private func click(_ char: Character) {
        label.mouseDown(with: event(.leftMouseDown, char: char))
        label.mouseUp(with: event(.leftMouseUp, char: char))
    }

    func testClickTellsOfTable() {
        label.tableAction = { [unowned self] in self.tapped.append($0) }
        click("一")
        XCTAssertEqual(tapped.map(\.tableIndex), [0])
        XCTAssertEqual(tapped.first?.cell?.column, 0)
    }

    func testLinkInTableIsFollowed() {
        label.tableAction = { [unowned self] in self.tapped.append($0) }
        label.linkAction = { [unowned self] in self.followed.append($0) }
        click("二")
        XCTAssertEqual(followed, [STLink("a")])
        XCTAssertTrue(tapped.isEmpty, "リンクの上では表は知らされない")
    }

    func testDragOffTableCancels() {
        label.tableAction = { [unowned self] in self.tapped.append($0) }
        label.mouseDown(with: event(.leftMouseDown, char: "一"))
        label.mouseDragged(with: event(.leftMouseDragged, char: "一", offset: 150))
        label.mouseUp(with: event(.leftMouseUp, char: "一", offset: 150))
        XCTAssertTrue(tapped.isEmpty)
    }

    func testNoActionNoTap() {
        click("一")
        XCTAssertTrue(tapped.isEmpty)
        XCTAssertFalse(label.acceptsFirstMouse(for: event(.leftMouseDown, char: "一")))
    }

    func testClickOffTableDoesNothing() {
        label.tableAction = { [unowned self] in self.tapped.append($0) }
        click("前")
        XCTAssertTrue(tapped.isEmpty)
        XCTAssertTrue(label.acceptsFirstMouse(for: event(.leftMouseDown, char: "一")))
    }
}
#endif
