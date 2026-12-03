/*
RichTextContentView.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import SwiftUI
import stone_engine

/// What a rich text can carry, a page for each.
///
/// The way the text is set — across the page or down it, and how large — is
/// chosen once and kept from page to page, since every page is worth looking
/// at both ways
struct RichTextContentView: View {
    @State private var selection: RichTextDemo? = .style
    @State private var direction = STDirection.lrTb
    @State private var fontSize: CGFloat = 17

    var body: some View {
        NavigationSplitView {
            List(RichTextDemo.allCases, selection: $selection) { demo in
                Label(demo.title, systemImage: demo.systemImage)
                    .tag(demo)
            }
            .navigationTitle("リッチテキスト")
        } detail: {
            if let demo = selection {
                RichTextDemoPage(demo: demo, direction: $direction, fontSize: $fontSize)
                    .id(demo)
            }
            else {
                Text("左の一覧から選んでください")
                    .foregroundStyle(.secondary)
            }
        }
        #if os(macOS)
        .frame(minWidth: 820, minHeight: 600)
        #endif
    }
}

/// The pages
enum RichTextDemo: String, CaseIterable, Identifiable {
    case style
    case link
    case inlineAttachment
    case block
    case float
    case table
    case markdown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .style: return "文字の装飾"
        case .link: return "リンク"
        case .inlineAttachment: return "行内の画像とビュー"
        case .block: return "段落と箱"
        case .float: return "回り込み"
        case .table: return "表"
        case .markdown: return "Markdown"
        }
    }

    var systemImage: String {
        switch self {
        case .style: return "bold.italic.underline"
        case .link: return "link"
        case .inlineAttachment: return "photo"
        case .block: return "text.quote"
        case .float: return "doc.richtext"
        case .table: return "tablecells"
        case .markdown: return "number"
        }
    }

    /// What the page shows, in a word or two
    var summary: String {
        switch self {
        case .style: return "STStyle：太字、色、縮小、上付き・下付き、背景、下線・取り消し線、圏点。ルビとも重ねられます。"
        case .link: return "STInline.link：タップ・クリックで onOpenLink に渡ります。リンクの値は URL に限りません。"
        case .inlineAttachment: return "STInline.attachment：画像は CGImage を、ビューは attachmentView の SwiftUI ビューを、文字と同じ行に置きます。"
        case .block: return "STParagraphStyle と STContainer：字下げ、ぶら下げ、揃え、行単位の空き、背景と枠の箱、段落の間の画像。"
        case .float: return "STFloat：画像やビューを行の端に寄せ、文字を回り込ませます。clear で図の下から始められます。"
        case .table: return "STTable：列の幅、揃え、行・列の結合、見出しの行。縦書きでは行が右から左へ並びます。"
        case .markdown: return "STMarkdownParser：Markdown を読み、見出し、強調、リスト、引用、コード、表、リンクを組みます。"
        }
    }
}

/// The settings every page shares
struct RichTextControls: View {
    @Binding var direction: STDirection
    @Binding var fontSize: CGFloat

    var body: some View {
        HStack(spacing: 16) {
            Picker("組み方向", selection: $direction) {
                Text("横書き").tag(STDirection.lrTb)
                Text("縦書き").tag(STDirection.tbRl)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            .accessibilityIdentifier("directionPicker")

            HStack {
                Text("文字サイズ \(Int(fontSize))")
                    .monospacedDigit()
                Slider(value: $fontSize, in: 12 ... 28, step: 1)
                    .accessibilityIdentifier("fontSizeSlider")
            }
        }
        .font(.callout)
    }
}

#Preview {
    RichTextContentView()
}
