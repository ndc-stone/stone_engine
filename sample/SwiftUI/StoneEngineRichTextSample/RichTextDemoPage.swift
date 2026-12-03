/*
RichTextDemoPage.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import SwiftUI
import StoneEngineSwiftUI
import stone_engine

/// One page: what it shows, and the document set in a label
struct RichTextDemoPage: View {
    let demo: RichTextDemo
    @Binding var direction: STDirection
    @Binding var fontSize: CGFloat

    /// The link opened last, said at the foot of the page
    @State private var openedLink: String?

    /// The Markdown the last page sets, which can be written into
    @State private var markdown = RichTextSamples.markdown

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RichTextControls(direction: $direction, fontSize: $fontSize)

            Text(demo.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if demo == .markdown {
                MarkdownEditor(text: $markdown)
            }

            scrollingLabel
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))

            if let openedLink = openedLink {
                Label(openedLink, systemImage: "hand.tap")
                    .font(.callout)
                    .foregroundStyle(.tint)
                    .transition(.opacity)
                    .accessibilityIdentifier("openedLink")
            }
        }
        .padding()
        .navigationTitle(demo.title)
        .animation(.default, value: openedLink)
    }

    //--------------------------------------------------------------//
    // MARK: - Label
    //--------------------------------------------------------------//

    /// The label, in a scroll view that goes the way the lines are stacked:
    /// down across the page, and to the left down it
    @ViewBuilder
    private var scrollingLabel: some View {
        switch direction {
        case .lrTb:
            ScrollView(.vertical) {
                label.padding(12)
            }
        case .tbRl:
            ScrollView(.horizontal) {
                label.padding(12)
            }
            .defaultScrollAnchor(.trailing)
        }
    }

    private var label: some View {
        let view: STLabelView
        if demo == .markdown {
            view = STLabelView(
                markdown,
                textParser: STMarkdownParser(rubyNotation: .aozora),
                direction: direction,
                fontSize: fontSize,
                lineHeightScale: 1.75
            )
        }
        else {
            view = STLabelView(
                RichTextSamples.document(for: demo),
                direction: direction,
                fontSize: fontSize,
                lineHeightScale: 1.75
            )
        }
        return view
            .onOpenLink { link in
                openedLink = describe(link)
            }
            .attachmentView { attachment in
                RichTextAttachmentView(attachment: attachment)
            }
    }

    /// What a link that was opened is said as
    private func describe(_ link: STLink) -> String {
        if let url = link.url {
            return "開いたリンク：\(url.absoluteString)"
        }
        return "開いたリンク：\(link.value)"
    }
}

/// Where the Markdown is written
private struct MarkdownEditor: View {
    @Binding var text: String

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.callout, design: .monospaced))
            .frame(height: 160)
            .scrollContentBackground(.hidden)
            .padding(6)
            .background(.quaternary.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier("markdownEditor")
    }
}
