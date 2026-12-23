/*
縦組みのグリフ差し替えが、フォントごとの表を使うことの検証。

差し替え表はフォントごとに持つ。表を取り違えると、グリフIDは
フォントごとに違うので、別のフォントの無関係なグリフを引くことになり、
その文字は空白か別物になって出る。横組みはこの差し替えを通らないため、
取り違えても気づけない。
*/

// The fonts are found by CoreText
#if canImport(CoreText)
import XCTest
import CoreText
@testable import stone_engine

final class STVerticalSubstitutionTests: XCTestCase {
    /// 日本語フォント。縦組みの字形を持つ。
    private let kanaFontName = "HiraginoSans-W3"

    /// ラテン文字のフォント。仮名の縦組みの字形は持たない。
    private let latinFontName = "HelveticaNeue"

    /// fontNameでcharを組むときのグリフID。
    private func glyph(of char: Character, fontName: String) -> CGGlyph? {
        let font = CTFontCreateWithName(fontName as CFString, 17, nil)
        let chars = Array(String(char).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        guard CTFontGetGlyphsForCharacters(font, chars, &glyphs, chars.count) else { return nil }
        guard let glyph = glyphs.first, glyph != 0 else { return nil }

        return glyph
    }

    /// 縦組みの字形を持つ文字のうち、日本語フォントで引けたもの。
    private func kanaGlyphWithVerticalForm() throws -> CGGlyph {
        for char in ["、", "。", "「", "」", "ー"] {
            guard let glyph = glyph(of: Character(char), fontName: kanaFontName) else { continue }
            guard STTextVerticalSubstitutionGlyphWithGlyph(fontName: kanaFontName, glyph: glyph) != 0 else { continue }

            return glyph
        }

        throw XCTSkip("縦組みの字形を持つ文字が\(kanaFontName)で見つからない")
    }

    /// 仮名の縦組みの字形を、ラテン文字のフォントが持っていると答えないこと。
    ///
    /// 表を取り違えていると、日本語フォントの表を引いて字形を見つけてしまう。
    func testLatinFontHasNoKanaVerticalForm() throws {
        let glyph = try kanaGlyphWithVerticalForm()
        XCTAssertEqual(
            STTextVerticalSubstitutionGlyphWithGlyph(fontName: latinFontName, glyph: glyph), 0,
            "\(latinFontName)が仮名の縦組みの字形を返している。別のフォントの表を引いている"
        )
    }

    /// 登録されていないフォントが、登録済みのフォントの答えを受け取らないこと。
    func testUnregisteredFontDoesNotBorrowAnotherTable() throws {
        let glyph = try kanaGlyphWithVerticalForm()
        let kanaSubstitution = STTextVerticalSubstitutionGlyphWithGlyph(fontName: kanaFontName, glyph: glyph)
        XCTAssertNotEqual(kanaSubstitution, 0, "前提が崩れている")

        // 実在しないフォントには、引ける表が無い
        XCTAssertEqual(
            STTextVerticalSubstitutionGlyphWithGlyph(fontName: "NoSuchFont-Regular", glyph: glyph), 0,
            "登録されていないフォントが、別のフォントの表を引いている"
        )
    }

    /// 複数のスレッドから同時に引いても、1つずつ引いたときと同じ答えが返ること。
    ///
    /// 差し替え表とGSUBの表はプロセスで1つを共有する。ロックが無いと、
    /// 表を作っている途中のものを別のスレッドが読み、フォントを切り替えた
    /// ときに解放されたGSUBの表を読んで、違う字形を返したり落ちたりする。
    func testConcurrentLookupsMatchSerial() throws {
        let fontNames = ["HiraginoSans-W3", "HiraginoSans-W6", "HiraMinProN-W3", "HiraMinProN-W6", "HiraMaruProN-W4"]
            .filter { CTFontCopyPostScriptName(CTFontCreateWithName($0 as CFString, 17, nil)) as String == $0 }
        guard fontNames.count >= 2 else { throw XCTSkip("日本語フォントが2つ以上見つからない") }
        let glyphs = (0 ..< 4000).map { STGlyph($0) }

        // 表の無い状態から、フォントを入れ替えながら同時に引く
        STTextSubstitutionGlyph.removeAllTables()
        let jobs = fontNames.count * 8
        var concurrent = [[STGlyph]](repeating: [], count: jobs)
        concurrent.withUnsafeMutableBufferPointer { results in
            nonisolated(unsafe) let results = results
            DispatchQueue.concurrentPerform(iterations: jobs) { job in
                let fontName = fontNames[job % fontNames.count]
                // ジョブごとに順番をずらし、同じグリフを同時に引かせる
                let offset = (job / fontNames.count) * 97
                var answers = [STGlyph](repeating: 0, count: glyphs.count)
                if job % 2 == 0 {
                    // 1つずつ引く
                    for k in 0 ..< glyphs.count {
                        let index = (k + offset) % glyphs.count
                        answers[index] = STTextVerticalSubstitutionGlyphWithGlyph(fontName: fontName, glyph: glyphs[index])
                    }
                } else {
                    // パーサーと同じく、まとめて差し替える。字形の無いグリフは0にする
                    for start in stride(from: 0, to: glyphs.count, by: 50) {
                        let indices = Array(start ..< min(start + 50, glyphs.count)).map { ($0 + offset) % glyphs.count }
                        var run = glyphs
                        STTextSubstitutionGlyph.substituteVerticalGlyphs(fontName: fontName, glyphs: &run, at: indices)
                        for index in indices { answers[index] = run[index] == glyphs[index] ? 0 : run[index] }
                    }
                }
                results[job] = answers
            }
        }

        // 表の無い状態から、1つずつ引く
        STTextSubstitutionGlyph.removeAllTables()
        let serial = fontNames.map { fontName in
            glyphs.map { STTextVerticalSubstitutionGlyphWithGlyph(fontName: fontName, glyph: $0) }
        }

        XCTAssertTrue(serial.contains { $0.contains { $0 != 0 } }, "前提が崩れている。縦組みの字形が1つも引けない")
        for job in 0 ..< jobs {
            XCTAssertEqual(concurrent[job], serial[job % fontNames.count], "\(fontNames[job % fontNames.count])の答えが、同時に引いたときだけ違う")
        }
    }
}

#endif // canImport(CoreText)
