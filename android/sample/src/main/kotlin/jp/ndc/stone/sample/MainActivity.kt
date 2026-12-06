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
import androidx.compose.foundation.layout.Column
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
import jp.ndc.stone.StoneBoxStyle
import jp.ndc.stone.StoneEmphasisMark
import jp.ndc.stone.StoneLabel
import jp.ndc.stone.StoneLabelStyle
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
            var clicked by remember { mutableStateOf("リンクをタップしてください") }
            Column(Modifier.fillMaxSize().background(ComposeColor.White).safeDrawingPadding()) {
                BasicText(clicked, Modifier.fillMaxWidth().padding(12.dp), style = TextStyle(fontSize = 14.sp, color = ComposeColor.DarkGray))
                // Vertical lines go from right to left: scrolled from the right end
                val scroll = rememberScrollState(Int.MAX_VALUE)
                Box(Modifier.fillMaxSize().horizontalScroll(scroll, reverseScrolling = false)) {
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
