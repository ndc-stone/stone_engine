/*
RichTextSamples.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import SwiftUI
import stone_engine

/// The documents the pages set
enum RichTextSamples {
    static func document(for demo: RichTextDemo) -> STDocument {
        switch demo {
        case .style: return style
        case .link: return link
        case .inlineAttachment: return inlineAttachment
        case .block: return block
        case .float: return float
        case .table: return table
        case .markdown: return STMarkdownParser(rubyNotation: .aozora).document(from: markdown)
        }
    }

    /// A heading: a bold paragraph, with a line left before it
    private static func heading(_ text: String) -> STParagraph {
        STParagraph(style: STParagraphStyle(spaceBefore: 1)) {
            STInline.span(.bold) { text }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Style
    //--------------------------------------------------------------//

    static var style: STDocument {
        STDocument {
            STParagraph(style: .indented) {
                "吾輩は"
                STInline.span(.bold) { "猫" }
                "である。名前は"
                STInline.span(.color(.systemRed)) { "まだ無い" }
                "。どこで生れたか"
                STInline.span(.emphasis()) { "とんと" }
                "見当がつかぬ。"
            }
            heading("太字と色")
            STParagraph {
                STInline.span(.bold) { "太字" }
                "、"
                STInline.span(.color(.systemBlue)) { "青" }
                "、"
                STInline.span(STStyle(color: .systemGreen, isBold: true)) { "緑の太字" }
                "。入れ子にすると、"
                STInline.span(.color(.systemPurple)) {
                    "紫の中の"
                    STInline.span(.bold) { "太字" }
                    "も紫"
                }
                "になります。"
            }
            heading("大きさと上付き・下付き")
            STParagraph {
                "本文と"
                STInline.span(STStyle(fontScale: 0.75)) { "小さめの文字" }
                "。水は H"
                STInline.span(.subscript) { "2" }
                "O、面積は 10m"
                STInline.span(.superscript) { "2" }
                "、注は本文"
                STInline.span(.superscript) { "※1" }
                "のように。"
            }
            heading("背景と線")
            STParagraph {
                STInline.span(STStyle(backgroundColor: .systemYellow.withAlphaComponent(0.4))) { "蛍光ペンの背景" }
                "、"
                STInline.span(STStyle(lineDecoration: .underline)) { "下線（縦書きでは右に）" }
                "、"
                STInline.span(STStyle(lineDecoration: .strikethrough)) { "取り消し線" }
                "。"
            }
            heading("圏点とルビ")
            STParagraph {
                STInline.span(.emphasis(.sesame)) { "ゴマ点" }
                "、"
                STInline.span(.emphasis(.dot)) { "黒丸" }
                "、"
                STInline.span(.emphasis(.circle)) { "白丸" }
                "。ルビは"
                STInline.ruby("羅生門", reading: "らしょうもん")
                "の下で"
                STInline.span(.bold) { STInline.ruby("雨止", reading: "あまや") }
                "みを待っていた、のように装飾と重ねられます。"
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Link
    //--------------------------------------------------------------//

    static var link: STDocument {
        STDocument {
            STParagraph(style: .indented) {
                "リンクは"
                STInline.link(URL(string: "https://www.apple.com/jp/")!) { "ウェブのページ" }
                "に限りません。"
                STInline.link(STLink("note:1")) { "注の一" }
                "や"
                STInline.link(STLink("glossary:行取り")) { "用語の説明" }
                "のように、アプリの中の何にでも結び付けられます。押すと、下に開いたリンクが出ます。"
            }
            STParagraph(style: .indented) {
                "リンクの中の装飾も、そのまま効きます。"
                STInline.link(STLink("bold")) {
                    "ここは"
                    STInline.span(.bold) { "太字を含む" }
                    "リンク"
                }
                "。行をまたぐ長いリンクも、"
                STInline.link(STLink("long")) { "折り返したどちらの行を押しても同じリンクとして扱われます" }
                "。"
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Inline attachment
    //--------------------------------------------------------------//

    static var inlineAttachment: STDocument {
        STDocument {
            STParagraph(style: .indented) {
                "行の中に画像"
                STInline.attachment(.image(RichTextImages.sky, size: CGSize(width: 18, height: 18)))
                "を置けます。文字と同じく一字として数え、禁則や折り返しもそのまま効きます。"
                STInline.attachment(.image(RichTextImages.sunset, size: CGSize(width: 18, height: 18)))
                STInline.attachment(.image(RichTextImages.leaf, size: CGSize(width: 18, height: 18)))
            }
            STParagraph(style: .indented) {
                "SwiftUI のビューも置けます。"
                STInline.attachment(.view(RichTextAttachmentID.badge.rawValue, size: CGSize(width: 22, height: 16)))
                "のような印や、押せるスイッチ"
                STInline.attachment(.view(RichTextAttachmentID.toggle.rawValue, size: CGSize(width: 40, height: 22)))
                "、タップで伸びるゲージ"
                STInline.attachment(.view(RichTextAttachmentID.gauge.rawValue, size: CGSize(width: 60, height: 16)))
                "も、行の中で動きます。"
            }
            STParagraph(style: .indented) {
                "行の高さより大きなものは、行間にはみ出して置かれ、行送りは変わりません。"
                STInline.attachment(.image(RichTextImages.sky, size: CGSize(width: 26, height: 26)))
                "ベースラインに揃える指定もあります"
                STInline.attachment(.image(RichTextImages.leaf, size: CGSize(width: 12, height: 12), alignment: .baseline))
                "。"
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Block
    //--------------------------------------------------------------//

    static var block: STDocument {
        STDocument {
            STParagraph(style: .indented) {
                "段落ごとに字下げや揃え、前後の空きを指定できます。空きは行単位なので、どの行も行送りの格子に乗ったままです。"
            }
            STParagraph(style: STParagraphStyle(textAlign: .center, spaceBefore: 1)) {
                STInline.span(.bold) { "中央揃えの見出し" }
            }
            STParagraph(style: STParagraphStyle(firstLineIndent: -1, startIndent: 1)) {
                "・ぶら下げの項目。二行目からは一字下がって、先頭の記号の後ろに揃います。"
            }
            STParagraph(style: STParagraphStyle(firstLineIndent: -1, startIndent: 1)) {
                "・もう一つの項目。"
            }
            STContainer(style: STBoxStyle.quotation.with { $0.spaceBefore = 1; $0.spaceAfter = 1 }) {
                STParagraph {
                    "引用の箱。行頭の側に線を引き、縦書きでは天の側に引きます。"
                }
                STContainer(style: STBoxStyle(
                    startMargin: 1, endMargin: 1, startPadding: 0.5, endPadding: 0.5,
                    backgroundColor: .systemBlue.withAlphaComponent(0.1),
                    borderColor: .systemBlue, borderWidth: 1
                )) {
                    STParagraph(style: STParagraphStyle(textAlign: .center)) { "入れ子の箱" }
                }
            }
            STAttachment.view(RichTextAttachmentID.card.rawValue, size: CGSize(width: 180, height: 90))
            STParagraph(style: STParagraphStyle(textAlign: .trailng, spaceBefore: 1)) {
                "段落の間にビューを置き、この行は末尾揃え。"
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Float
    //--------------------------------------------------------------//

    static var float: STDocument {
        let text = "吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番獰悪な種族であったそうだ。この書生というのは時々我々を捕えて煮て食うという話である。しかしその当時は何という考もなかったから別段恐しいとも思わなかった。"
        return STDocument {
            STFloat(.view(RichTextAttachmentID.photo.rawValue, size: CGSize(width: 96, height: 96)))
            STParagraph(style: .indented) { text }
            STFloat(.image(RichTextImages.sunset, size: CGSize(width: 64, height: 64)), side: .end)
            STParagraph(style: .indented) { text }
            STParagraph(style: STParagraphStyle(spaceBefore: 1, clear: .both)) {
                STInline.span(.bold) { "clear" }
                "を指定した段落は、図の下から始まります。"
            }
            STContainer(style: STBoxStyle(
                startPadding: 1, endPadding: 1, spaceBefore: 1,
                backgroundColor: .systemGray.withAlphaComponent(0.12)
            )) {
                STFloat(.image(RichTextImages.leaf, size: CGSize(width: 48, height: 48)))
                STParagraph { "箱の中にも置けます。箱は図の下端を越えてから閉じます。" }
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Table
    //--------------------------------------------------------------//

    static var table: STDocument {
        STDocument {
            STParagraph(style: .indented) { "列の幅は中身に合わせて決まり、入りきらない列は折り返します。" }
            STTable(
                style: STTableStyle(
                    columns: [STTableColumn(), STTableColumn(textAlign: .center), STTableColumn()],
                    spaceBefore: 1,
                    headerBackgroundColor: .systemGray.withAlphaComponent(0.15)
                ),
                headerRowCount: 1
            ) {
                STTableRow {
                    STTableCell { STParagraph { STInline.span(.bold) { "語" } } }
                    STTableCell { STParagraph { STInline.span(.bold) { "読み" } } }
                    STTableCell { STParagraph { STInline.span(.bold) { "意味" } } }
                }
                STTableRow {
                    STTableCell(rowSpan: 2) { STParagraph { STInline.ruby("猫", reading: "ねこ") } }
                    "ねこ"
                    "人に飼われる小さな獣。鼠をよく捕る。"
                }
                STTableRow { "ネコ"; "片仮名の表記。" }
                STTableRow {
                    STTableCell { STParagraph { "犬" } }
                    "いぬ"
                    STTableCell(backgroundColor: .systemYellow.withAlphaComponent(0.25)) {
                        STParagraph {
                            "人によく"
                            STInline.span(.bold) { "なつく" }
                            "獣。"
                            STInline.link(STLink("dog")) { "詳しく" }
                        }
                    }
                }
                STTableRow {
                    STTableCell("三列をまたぐセル", columnSpan: 3)
                }
            }
            STParagraph(style: STParagraphStyle(spaceBefore: 1)) { "幅いっぱいに広げ、列の比率を決めた表。" }
            STTable(style: STTableStyle(
                columns: [STTableColumn(width: .fraction(0.3)), STTableColumn(width: .auto, textAlign: .trailng)],
                fillsWidth: true,
                spaceBefore: 1
            )) {
                STTableRow { "項目"; "金額" }
                STTableRow { "書籍"; "1,800円" }
                STTableRow { "文具"; "320円" }
            }
        }
    }

    //--------------------------------------------------------------//
    // MARK: - Markdown
    //--------------------------------------------------------------//

    static let markdown = """
    # 吾輩は猫である

    吾輩は**猫**である。名前は*まだ*無い。どこで生れたかとんと見当がつかぬ。~~取り消し~~も読めます。ルビは青空文庫の記法で、｜吾輩《わがはい》のように書けます。

    - 箇条書きの項目
    - 二つ目の項目
      - 入れ子の項目

    1. 番号付きの項目
    2. 二つ目

    > 引用の段落は、引用の箱に入ります。

    ```
    let label = STLabelView(text)
    ```

    | 語 | 読み | 意味 |
    |:---|:---:|---:|
    | 猫 | ねこ | 小さな獣 |
    | 犬 | いぬ | |

    [stone のリポジトリ](https://github.com/)へのリンク。
    """
}

extension STBoxStyle {
    /// The style with something changed
    func with(_ change: (inout STBoxStyle) -> Void) -> STBoxStyle {
        var style = self
        change(&style)
        return style
    }
}
