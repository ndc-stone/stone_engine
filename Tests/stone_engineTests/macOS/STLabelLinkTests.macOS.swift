/*
STLabelLinkTests.swift

ラベルの上でリンクをクリックしたときの振る舞いを検証する。
実際のウインドウに載せ、マウスイベントを送る。
*/

#if os(macOS)
import XCTest
@testable import stone_engine

@MainActor
final class STLabelLinkTests: XCTestCase {

    private var window: NSWindow!
    private var label: STLabel!
    private var followed = [STLink]()

    override func setUp() async throws {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        label = STLabel(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        label.fontSize = 20
        label.document = STDocument {
            STParagraph { "前"; STInline.link(STLink("a")) { "リンク" }; "後" }
        }
        window.contentView?.addSubview(label)
        label.parseAndLayout()
        followed = []
    }

    override func tearDown() async throws {
        window.close()
        window = nil
        label = nil
    }

    private func event(_ type: NSEvent.EventType, runId: Int, offset: CGFloat = 0) -> NSEvent {
        let frame = label.context.runs[runId].frame
        let point = label.convert(CGPoint(x: frame.midX, y: frame.midY + offset), to: nil)
        return NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
    }

    func testClickFollowsLink() {
        label.linkAction = { [unowned self] in self.followed.append($0) }
        label.mouseDown(with: event(.leftMouseDown, runId: 2))
        label.mouseUp(with: event(.leftMouseUp, runId: 2))
        XCTAssertEqual(followed, [STLink("a")])
    }

    func testDragOffLinkCancels() {
        label.linkAction = { [unowned self] in self.followed.append($0) }
        label.mouseDown(with: event(.leftMouseDown, runId: 2))
        label.mouseDragged(with: event(.leftMouseDragged, runId: 2, offset: 60))
        label.mouseUp(with: event(.leftMouseUp, runId: 2, offset: 60))
        XCTAssertEqual(followed, [])
    }

    func testNoActionNoFollow() {
        label.mouseDown(with: event(.leftMouseDown, runId: 2))
        label.mouseUp(with: event(.leftMouseUp, runId: 2))
        XCTAssertTrue(followed.isEmpty)
        XCTAssertFalse(label.acceptsFirstMouse(for: event(.leftMouseDown, runId: 2)))
    }

    func testClickOffLinkDoesNothing() {
        label.linkAction = { [unowned self] in self.followed.append($0) }
        label.mouseDown(with: event(.leftMouseDown, runId: 0))
        label.mouseUp(with: event(.leftMouseUp, runId: 0))
        XCTAssertTrue(followed.isEmpty)
        XCTAssertTrue(label.acceptsFirstMouse(for: event(.leftMouseDown, runId: 2)))
    }
}
#endif
