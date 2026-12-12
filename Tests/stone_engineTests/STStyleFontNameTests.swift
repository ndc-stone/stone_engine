/*
STStyleFontNameTests.swift

STStyle.fontName で、スタイルを掛けた文字だけを別の書体で組むことの検証。

  - 指定の書体にグリフがある文字は、その書体で組まれる
  - グリフが無い文字や、プラットフォームに無い書体は、指定が無いときと同じ書体で組まれる
  - 指定の書体は、その文字が本来属す文字種として組まれる（倍率、縦組みでの倒し方）
  - スタイルを掛けていない文字は、指定の書体にフォールバックしない
*/

import XCTest
@testable import stone_engine

@MainActor
final class STStyleFontNameTests: STEngineTestCase {

    private static let italic = "TimesNewRomanPS-ItalicMT"

    private func layout(_ document: STDocument, direction: STDirection = .lrTb) -> STContext {
        let context = makeContext(direction: direction, fontSize: 20, renderSize: CGSize(width: 400, height: 400))
        STParser(context: context).parse(document: document)
        STLayout(context: context).layout()
        return context
    }

    private func document(_ before: String, styled: String, style: STStyle, _ after: String) -> STDocument {
        STDocument(blocks: [.paragraph(STParagraph([.text(before), .span(style, [.text(styled)]), .text(after)]))])
    }

    private func fontName(_ context: STContext, _ run: STRun) -> String {
        context.fontManager.fontName(fontId: run.fontId)
    }

    /// 指定の書体にグリフがある文字だけが、その書体で組まれること。
    func testStyledCharactersAreSetInTheFace() throws {
        try XCTSkipUnless(STFontBackend.hasFont(named: Self.italic), "\(Self.italic) が無い")

        let context = layout(document("x", styled: "xあ", style: STStyle(fontName: Self.italic), "x"))
        let runs = context.runs

        XCTAssertEqual(fontName(context, runs[1]), Self.italic, "スタイルを掛けたラテン文字が指定の書体で組まれていない")
        XCTAssertNotEqual(fontName(context, runs[2]), Self.italic, "指定の書体に無い日本語が指定の書体で組まれた")
        XCTAssertEqual(runs[2].fontId, context.fontManager.fontId(char: "あ"), "指定の書体に無い文字が、本来の書体で組まれていない")
        XCTAssertNotEqual(fontName(context, runs[0]), Self.italic, "スタイルの外の文字が指定の書体で組まれた")
        XCTAssertEqual(runs[0].fontId, runs[3].fontId, "スタイルの外の文字の書体が揃っていない")

        // 字幅は指定の書体のもの
        XCTAssertNotEqual(runs[1].advance.width, runs[0].advance.width, accuracy: 0.01, "字幅が指定の書体のものになっていない")
    }

    /// 指定の書体は、文字が本来属す文字種として組まれること。
    func testFaceIsSetAsTheCharactersScript() throws {
        try XCTSkipUnless(STFontBackend.hasFont(named: Self.italic), "\(Self.italic) が無い")

        let context = layout(document("あ", styled: "x", style: STStyle(fontName: Self.italic), "x"))
        let styled = context.runs[1]
        let plain = context.runs[2]

        XCTAssertEqual(context.fontManager.script(fontId: styled.fontId), .latin)
        XCTAssertEqual(context.fontManager.fontScale(fontId: styled.fontId), context.fontManager.fontScale(fontId: plain.fontId))
    }

    /// 縦組みでは、指定の書体のラテン文字も倒されること。
    func testFaceIsTurnedInVerticalText() throws {
        try XCTSkipUnless(STFontBackend.hasFont(named: Self.italic), "\(Self.italic) が無い")

        let context = layout(document("あ", styled: "xyz", style: STStyle(fontName: Self.italic), "あ"), direction: .tbRl)
        let styled = context.runs[1]

        XCTAssertEqual(fontName(context, styled), Self.italic)
        XCTAssertTrue(context.isClockwise(run: styled), "縦組みで指定の書体のラテン文字が倒されていない")
    }

    /// プラットフォームに無い書体は、指定が無いのと同じに組まれること。
    func testMissingFaceIsIgnored() {
        let context = layout(document("x", styled: "x", style: STStyle(fontName: "NoSuchFont-Italic"), "x"))

        XCTAssertEqual(context.runs[1].fontId, context.runs[0].fontId, "無い書体の指定で書体が変わった")
        XCTAssertEqual(context.runs[1].advance.width, context.runs[0].advance.width, accuracy: 0.001)
    }

    /// 指定の書体を足しても、文字種の書体の ID は変わらず、
    /// 指定の無い文字が指定の書体にフォールバックしないこと。
    func testStyleFacesDoNotTouchTheScriptsFaces() throws {
        try XCTSkipUnless(STFontBackend.hasFont(named: Self.italic), "\(Self.italic) が無い")

        let context = layout(document("x", styled: "θ", style: STStyle(fontName: Self.italic), "θ"))
        let before = context.fontManager.fontId(char: "θ")

        XCTAssertEqual(fontName(context, context.runs[1]), Self.italic)
        XCTAssertNotEqual(fontName(context, context.runs[2]), Self.italic, "スタイルの外の θ が指定の書体で組まれた")

        // 文字種の書体を組み直しても、指定の書体はその後ろに残る
        context.fontManager.refresh()
        XCTAssertEqual(context.fontManager.fontId(char: "θ"), before)
        XCTAssertEqual(context.fontManager.fontName(fontId: context.fontManager.fontId(char: "θ", fontName: Self.italic)), Self.italic)
    }

    /// 内側のスタイルの書体が優先されること。
    func testInnerFaceWins() {
        let outer = STStyle(fontName: "A")
        XCTAssertEqual(outer.applying(STStyle(fontName: "B")).fontName, "B")
        XCTAssertEqual(outer.applying(STStyle(isBold: true)).fontName, "A")
    }
}
