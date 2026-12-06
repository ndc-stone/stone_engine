/*
MainActivity.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone.sample

import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color as ComposeColor
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import jp.ndc.stone.StoneAttachment
import jp.ndc.stone.StoneDirection
import jp.ndc.stone.StoneTextField
import jp.ndc.stone.StoneBoxStyle
import jp.ndc.stone.StoneEmphasisMark
import jp.ndc.stone.StoneLabel
import jp.ndc.stone.StoneLabelStyle
import jp.ndc.stone.StoneMarkdownLabel
import jp.ndc.stone.StoneRubyNotation
import jp.ndc.stone.StoneParagraphStyle
import jp.ndc.stone.StoneStyle
import jp.ndc.stone.StoneLineDecoration
import jp.ndc.stone.StoneTableStyle
import jp.ndc.stone.stoneDocument

/** A rich text set vertically, in Compose, scrolled across */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            var page by remember { mutableIntStateOf(0) }
            Column(Modifier.fillMaxSize().background(ComposeColor.White).safeDrawingPadding().imePadding()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)) {
                    for ((index, title) in listOf("表示", "Markdown", "縦書きの編集", "横書きの編集").withIndex()) {
                        BasicText(
                            title,
                            Modifier
                                .padding(end = 8.dp)
                                .background(if (page == index) ComposeColor(0xFFE3E3E8) else ComposeColor.Transparent, RoundedCornerShape(6.dp))
                                .clickable { page = index }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                            style = TextStyle(fontSize = 14.sp),
                        )
                    }
                }
                when (page) {
                    0 -> LabelPage()
                    1 -> MarkdownPage()
                    2 -> EditorPage(StoneDirection.VERTICAL)
                    else -> EditorPage(StoneDirection.HORIZONTAL)
                }
            }
        }
    }

    @Composable
    private fun LabelPage() {
        var clicked by remember { mutableStateOf("リンクをタップしてください") }
        Column(Modifier.fillMaxSize()) {
            BasicText(clicked, Modifier.fillMaxWidth().padding(12.dp), style = TextStyle(fontSize = 14.sp, color = ComposeColor.DarkGray))
            // Vertical lines go from right to left: scrolled from the right end
            val scroll = rememberScrollState(Int.MAX_VALUE)
            Box(Modifier.fillMaxSize().horizontalScroll(scroll)) {
                StoneLabel(
                    document = document,
                    modifier = Modifier.fillMaxHeight().padding(16.dp),
                    style = StoneLabelStyle(fontSize = 18f),
                    onLinkClick = {
                        Log.i("StoneSample", "link $it")
                        clicked = "リンク: $it"
                    },
                    imageProvider = { id -> images[id] },
                    attachmentView = { id -> if (id == "counter") counterView() else null },
                )
            }
        }
    }

    /** A text in Markdown, its readings written as Aozora Bunko writes them */
    @Composable
    private fun MarkdownPage() {
        val scroll = rememberScrollState(Int.MAX_VALUE)
        Box(Modifier.fillMaxSize().horizontalScroll(scroll)) {
            StoneMarkdownLabel(
                markdown,
                Modifier.fillMaxHeight().padding(16.dp),
                StoneLabelStyle(fontSize = 17f, rubyNotation = StoneRubyNotation.AOZORA),
                onLinkClick = { Log.i("StoneSample", "link $it") },
            )
        }
    }

    /** A text edited where it is set, its length counted under it */
    @Composable
    private fun EditorPage(direction: StoneDirection) {
        var text by remember { mutableStateOf("吾輩は猫である。名前はまだ無い。\nどこで生れたかとんと見当がつかぬ。") }
        var selection by remember { mutableStateOf(0 to 0) }
        Column(Modifier.fillMaxSize()) {
            BasicText("${text.length} 文字　選択 ${selection.first}–${selection.second}", Modifier.fillMaxWidth().padding(horizontal = 12.dp), style = TextStyle(fontSize = 12.sp, color = ComposeColor.Gray))
            val field = Modifier.background(ComposeColor(0xFFF7F7F9))
            val style = StoneLabelStyle(direction = direction, fontSize = 18f)
            // At least as big as the room on the screen, and growing out of it
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val room = this
                if (direction == StoneDirection.VERTICAL) {
                    val scroll = rememberScrollState(Int.MAX_VALUE)
                    Box(Modifier.fillMaxSize().horizontalScroll(scroll)) {
                        StoneTextField(text, { text = it }, field.fillMaxHeight().widthIn(min = room.maxWidth), style) { start, end -> selection = start to end }
                    }
                } else {
                    Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                        StoneTextField(text, { text = it }, field.fillMaxWidth().heightIn(min = room.maxHeight), style) { start, end -> selection = start to end }
                    }
                }
            }
        }
    }

    private val images = mapOf(
        "square" to GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(0xFF4F8EF7.toInt(), 0xFFB04FF7.toInt())).apply {
            cornerRadius = 400f
        },
    )

    /** Compose among the characters: a counter that counts its taps */
    private fun counterView() = ComposeView(this).apply {
        setContent {
            var count by remember { mutableIntStateOf(0) }
            Box(
                Modifier.fillMaxSize().background(ComposeColor(0xFFFFE08A), RoundedCornerShape(6.dp)).clickable { count++ },
                contentAlignment = Alignment.Center,
            ) {
                BasicText("$count", Modifier.wrapContentSize(), style = TextStyle(fontSize = 13.sp))
            }
        }
    }

    private val markdown = """
        # 吾輩は猫である

        吾輩は**猫**である。名前は*まだ*無い。｜何処《どこ》で生れたかとんと見当がつかぬ。
        続きは[青空文庫](https://www.aozora.gr.jp/cards/000148/card789.html)で読めます。

        - 主人は教師
          - 胃弱
        - 細君

        1. 吾輩
        2. 三毛子

        > 吾輩はここで始めて人間というものを見た。

        | 名前 | 種族 |
        |---|:-:|
        | 吾輩 | 猫 |
        | 苦沙弥 | 人間 |

        ~~取り消し~~と`code`、2026年12月7日。
    """.trimIndent()

    private val document = stoneDocument {
        paragraph {
            bold { text("吾輩は猫である") }
        }
        paragraph(StoneParagraphStyle(firstLineIndent = 1f)) {
            text("吾輩は猫である。名前はまだ無い。どこで生れたかとんと")
            emphasis(StoneEmphasisMark.SESAME) { text("見当") }
            text("がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。吾輩はここで始めて")
            ruby("人間", "にんげん")
            text("というものを見た。しかもあとで聞くとそれは")
            color(0xFFC0392B.toInt()) { text("書生") }
            text("という人間中で一番")
            span(StoneStyle(lineDecoration = StoneLineDecoration.UNDERLINE)) { text("獰悪") }
            text("な種族であったそうだ。")
        }
        paragraph(StoneParagraphStyle(firstLineIndent = 1f)) {
            text("詳しくは")
            link("https://www.aozora.gr.jp/cards/000148/card789.html") { text("青空文庫") }
            text("で読めます。画像")
            attachment(StoneAttachment.image("square", 20f, 20f))
            text("や、数えるボタン")
            attachment(StoneAttachment.view("counter", 28f, 28f))
            text("も文字の間に置けます。2026年12月6日。")
        }
        box(StoneBoxStyle(startPadding = 1f, endPadding = 1f, paddingBefore = 1, paddingAfter = 1, backgroundColor = 0xFFF2F2F7.toInt(), borderColor = 0xFFC7C7CC.toInt(), spaceBefore = 1)) {
            text("囲みの中の段落です。背景と罫線を付けられます。")
        }
        table(headerRowCount = 1, style = StoneTableStyle(spaceBefore = 1, headerBackgroundColor = 0xFFEFEFF4.toInt())) {
            row { cell("書名"); cell("著者") }
            row { cell("吾輩は猫である"); cell("夏目漱石") }
            row { cell("羅生門"); cell("芥川龍之介") }
        }
    }
}
